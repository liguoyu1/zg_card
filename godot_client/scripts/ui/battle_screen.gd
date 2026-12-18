## 对战界面：手牌 / 战场 / 英雄 / 法力 / 日志 / 换牌 / 发现 / 结算。
##
## 界面只做三件事：把 BattleState 画出来、把手势翻译成引擎调用、按事件播动画。
## 规则一行都不在这里，改规则只动 domain/。
extends Control

## 本地玩家 / 对手的引擎侧 id。单机固定 p1 对 p2；联机按主客机决定
## （host 恒为 p1，与 Flutter 版 game_provider 的约定一致）。
var _my_pid := "p1"
## 本回合开始时我方的可用法力，用来算「这一回合花了多少」
var _turn_mana_at_start: int = 0
## 本回合我发起过几次随从交换、其中赚了几次（拼玩家能力画像）
var _turn_trades_made: int = 0
var _turn_trades_won: int = 0
## 本次交换打到的目标 uid，对方随从真死了才算「赚」
var _trade_targets: Array = []
var _opp_pid := "p2"

var engine: BattleEngine = null
var ai: AiController = null

var _opp_panel: VBoxContainer
var _opp_zone: PanelContainer
var _my_zone: PanelContainer
var _opp_board: HBoxContainer
var _my_board: HBoxContainer
var _my_panel: VBoxContainer
var _hand_row: HBoxContainer
var _hand_scroll: ScrollContainer
var _opp_hand_row: HBoxContainer
var _log_box: VBoxContainer
var _hint: Label
var _turn_label: Label
var _end_btn: Button
var _power_btn: Button
var _weapon_btn: Button
var _opp_wrap: Control
var _log_overlay: Control
var _turn_counter: Label

var _selected_card_uid: String = ""
var _selected_attacker: String = ""
## 英雄技能进入「选目标」态（源端 _InteractionMode.heroPowerTargeting）
var _power_targeting: bool = false
var _pending_targets: Array[String] = []
var _ai_busy: bool = false
var _mission_id: String = ""
var _training_id: String = ""
## 冒险征途局：带进 run_hp 起始血量，结束时把结算回传给冒险页
var _payload_deck: String = ""
var _run_mode: bool = false
var _run_hp: int = 0
var _damage_dealt: int = 0
var _log_lines: Array[String] = []
var _result_shown: bool = false
var _started_msec: int = 0
## AI 回合暂停（源里的 _aiPaused）：暂停只冻结 AI 推演，玩家自己的操作不受影响
var _ai_paused: bool = false
var _ai_phase: String = ""
var _ai_phase_label: Label
var _pause_btn: Button
var _pause_overlay: Control

# 回合计时：源里玩家回合 20 秒，超时自动结束回合（_startTurnTimer / _updateTimer）
const TURN_SECONDS := 20

## 新手保护（UX-2）：前 3 局回合时间放宽到 40s——20s 对没读过规则的玩家
## 是主要劝退点（三团评审 UX-2「阻断」）。第 4 局起回到 20s。
func _turn_budget() -> int:
	if int(Meta.stats.get("totalMatches", 0)) < 3:
		return 40
	return TURN_SECONDS
var _turn_left: float = 0.0
var _countdown_pulsing := false
var _fatigue_warned := false
var _fuse_bar: ProgressBar = null
var _fuse_fill: StyleBoxFlat = null
var _turn_owner: String = ""
var _countdown_label: Label
var _prep_layer: Control = null
# 伤害/增益飘字与死亡淡出（源 _diffPlayer / _showDamage / _showStatBuff / _dyingCards）
var _fx_layer: Control
var _snapshot: Dictionary = {}
# 攻击指向线：选中攻击者后从牌面拉到光标/目标，避免「点谁打谁」靠猜
var _aim_line: Line2D = null
var _aim_arrow: Polygon2D = null

# ── 联机（正式后台动作中继）──────────────────────────────────
var _online: bool = false
## 是否「PK 流程」：联机局恒为 true；匹配页降级出来的 AI 局虽然跑单机引擎，
## 但玩家是从匹配页进来的，中途退出同样要算逃跑（源端 isPkFlow: true）。
var _pk_flow: bool = false
## 本局实际发到手的金币与奖励卡稀有度（广告「双倍」要按同一份额再发一次）
var _last_reward_gold: int = 0
var _last_reward_rarity: int = Enums.COMMON
var _match_id: String = ""
var _is_host: bool = true
var _opp_id: String = ""
var _seq: int = 0
var _seen_seq: int = 0
var _remote_seed: int = 0
var _poll_timer: Timer = null
var _poll_busy: bool = false
var _sync_label: Label = null


func _ready() -> void:
	Audio.play_music("battle")
	_started_msec = Time.get_ticks_msec()
	_gold_at_start = Meta.gold
	UI.apply_base_size(get_window(), portrait_base())
	theme = UI.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(Backdrop.new())
	_read_payload()
	if _online and not _is_host:
		# 客机：先等主机的 seed，拿到之前不能建局（否则两边牌序不一致）
		await _wait_for_seed()
	_setup_engine()
	_build_ui()
	_layout_rows()
	_make_fx_layer()
	_snapshot = _snapshot_state()
	call_deferred("_battle_prep")
	resized.connect(_layout_rows)
	get_window().size_changed.connect(func() -> void:
		UI.apply_base_size(get_window(), portrait_base())
		_layout_rows())
	_refresh_all()
	# 首帧的固定行高度还没算完，刷新完再收敛一次，否则底部操作条会被顶出屏幕
	call_deferred("_layout_rows")
	if _online:
		_start_poll()
		if _is_host:
			_send("start", {"seed": engine.state.seed_value, "hero": str(Router.payload.get("hero", ""))})
			# 联机不做换牌：双方直接开打，省掉一轮需要对齐的交互
			engine.mulligan_replace(_my_pid, [])
			engine.mulligan_replace(_opp_pid, [])
			engine.start_battle()
			_send("begin", {})
	_show_mulligan()
	Analytics.track("battle_begin", _analytics_ctx())

## 埋点上下文：一条事件里带上模式/难度/双方英雄，后台才能按入口切漏斗
func _analytics_ctx() -> Dictionary:
	var mode := "solo"
	if _online:
		mode = "pk"
	elif _training_id != "":
		mode = "training"
	elif _run_mode:
		mode = "adventure"
	elif _mission_id != "":
		mode = "adventure"
	return {
		"mode": mode,
		"difficulty": ai.difficulty if ai != null else -1,
		"hero_id": str(engine.state.player(_my_pid).hero.id) if engine != null else "",
		"opp_hero_id": str(engine.state.player(_opp_pid).hero.id) if engine != null else "",
	}


## 玩家回合 20 秒倒计时：超时按「结束回合」处理，与源一致
func _process(delta: float) -> void:
	# ST-08/C04：切后台回来那一帧 delta 可能是几十秒——原样扣会把玩家的
	# 回合瞬间烧光、按超时判负。前台计时用 clamp 到单帧上限；
	# 真正的「挂机时长」由 NOTIFICATION_APPLICATION_* 事件另算（不在本帧）。
	delta = minf(delta, 0.1)
	_update_aim()
	if engine == null or _result_shown or engine.state.is_ended():
		return
	if not engine.is_my_turn(_my_pid) or _ai_busy:
		if _countdown_label != null:
			_countdown_label.text = ""
		return
	var owner := str(engine.state.turn_number)
	if owner != _turn_owner:
		_turn_owner = owner
		_turn_left = float(_turn_budget())
		_countdown_pulsing = false
		if _fuse_bar != null:
			_fuse_bar.value = 1.0
	_turn_left = maxf(_turn_left - delta, 0.0)
	if _countdown_label != null:
		_countdown_label.text = "%ds" % int(ceil(_turn_left))
		# 三级紧迫感：>10s 金 / ≤10s 琥珀 / ≤5s 红 + 脉冲（尊重 motion 设置）
		_countdown_label.add_theme_color_override("font_color",
				UI.CRIMSON if _turn_left <= 5.0 else
				(Color("#e8a33d") if _turn_left <= 10.0 else UI.GOLD))
		# 引信随时间燃短；颜色与数字同步三级变化
		if _fuse_bar != null:
			_fuse_bar.value = clampf(_turn_left / float(_turn_budget()), 0.0, 1.0)
			_fuse_fill.bg_color = UI.CRIMSON if _turn_left <= 5.0 else \
					(Color("#e8a33d") if _turn_left <= 10.0 else UI.GOLD)
		if _turn_left <= 5.0 and not _countdown_pulsing and bool(SaveData.get_setting("motion", true)):
			_countdown_pulsing = true
			var pt := _countdown_label.create_tween().set_loops()
			pt.tween_property(_countdown_label, "modulate:a", 0.45, 0.35)
			pt.tween_property(_countdown_label, "modulate:a", 1.0, 0.35)
	if _turn_left <= 0.0:
		_turn_owner = ""
		_on_end_turn()


## 开战准备：把双方手牌/牌库/场上的卡图先加载并显示进度（源 _beginBattlePrep，最长 3 秒）
func _battle_prep() -> void:
	var ids: Array[String] = []
	for pid in [_my_pid, _opp_pid]:
		var p := engine.state.player(pid)
		if p == null:
			continue
		for c in p.hand:
			ids.append(c.base_id)
		for c in p.deck:
			ids.append(c.base_id)
		for c in p.board:
			ids.append(c.base_id)
	if ids.is_empty():
		return
	_prep_layer = ColorRect.new()
	(_prep_layer as ColorRect).color = UI.INK
	_prep_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_prep_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_prep_layer)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_prep_layer.add_child(center)
	var box := UI.vbox(12)
	center.add_child(box)
	box.add_child(UI.label(Locale.t("game.deploying", {}, "Preparing..."), UI.FS_H3,
			UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(240, 8)
	bar.show_percentage = false
	bar.max_value = 100.0
	box.add_child(bar)

	var total := ids.size()
	var loaded := 0
	var waited := 0.0
	while loaded < total and waited < 3.0:
		var batch := mini(6, total - loaded)
		for i in range(batch):
			Database.card_texture(ids[loaded])
			loaded += 1
		bar.value = float(loaded) / float(total) * 100.0
		waited += 0.05
		await get_tree().create_timer(0.05).timeout
	if _prep_layer != null:
		_prep_layer.queue_free()
		_prep_layer = null


func _read_payload() -> void:
	var payload := Router.payload
	# 对局前在选英雄页挑的卡组 id（空则用启用卡组）
	_payload_deck = str(payload.get("deck", ""))
	_online = bool(payload.get("online", false))
	_pk_flow = bool(payload.get("pk_flow", _online))
	if not _online:
		return
	_is_host = bool(payload.get("is_host", true))
	_match_id = str(payload.get("match_id", ""))
	_opp_id = str(payload.get("opp_id", ""))
	_my_pid = "p1" if _is_host else "p2"
	_opp_pid = "p2" if _is_host else "p1"


# ── 初始化 ─────────────────────────────────────────────────

func _setup_engine() -> void:
	var payload := Router.payload
	var hero_id := str(payload.get("hero", ""))
	_mission_id = str(payload.get("mission", ""))
	_training_id = str(payload.get("training", ""))
	_run_mode = bool(payload.get("adventure", false))
	_run_hp = int(payload.get("run_hp", 0))
	var diff := int(payload.get("difficulty", SaveData.get_setting("difficulty", 1)))
	if _mission_id != "":
		diff = mini(diff, 2)   # AI 只有三档，极难关按「难」跑

	var my_hero := Database.hero(hero_id)
	if my_hero == null:
		var all := Database.all_heroes()
		my_hero = all[0] if not all.is_empty() else null

	var enemy_hero: HeroData = Database.hero(str(payload.get("enemy_hero", "")))
	if enemy_hero == null:
		# 普通对局：对手优先取不同学派，避免镜像对局太单调
		for h in Database.all_heroes():
			if my_hero != null and h.class_id != my_hero.class_id:
				enemy_hero = h
				break
	if enemy_hero == null:
		var candidates := Database.all_heroes()
		enemy_hero = candidates[0] if not candidates.is_empty() else my_hero

	engine = BattleEngine.new()
	if _online:
		# 联机固定用学派预设牌组：两端都能独立算出同一份牌表，
		# 不必把自定义卡组发过去，天然保证牌序一致。
		var p1_hero: HeroData = my_hero if _is_host else enemy_hero
		var p2_hero: HeroData = enemy_hero if _is_host else my_hero
		var seed_now := _remote_seed if not _is_host else int(Time.get_unix_time_from_system() * 1000.0) & 0x7FFFFFFF
		engine.create_match(p1_hero, p2_hero,
				Database.preset_deck(p1_hero.class_id), Database.preset_deck(p2_hero.class_id), seed_now)
		_my_pid = "p1" if _is_host else "p2"
		_opp_pid = "p2" if _is_host else "p1"
		ai = null
		return
	# 玩家牌组：对局前选定的卡组优先，其次启用卡组，无效时回落该学派预设（Decks.cards_of 已做保底）
	var want_deck := str(_payload_deck)
	var my_deck := Decks.cards_of(want_deck, my_hero.class_id if my_hero != null else "neutral")
	var enemy_deck := Database.preset_deck(enemy_hero.class_id if enemy_hero != null else "neutral")
	engine.create_match(my_hero, enemy_hero, my_deck, enemy_deck, 0)
	# 征途局：血量跨节点延续，用征途当前血量作为开局血量（上限仍是英雄血量）
	if _run_mode and _run_hp > 0:
		var me := engine.state.player("p1")
		if me != null:
			me.health = mini(_run_hp, me.health)
	ai = AiController.new(engine, diff)


func portrait_base() -> bool:
	return true


func _build_ui() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 6)
	root.alignment = BoxContainer.ALIGNMENT_CENTER
	margin.add_child(root)

	# 上下严格镜像：对手(英雄 / 手牌背 / 战场) ↔ 中线 ↔ 我(战场 / 手牌 / 英雄 / 操作条)
	_opp_panel = UI.vbox(0)
	root.add_child(_hero_block(_opp_panel, false))

	_opp_hand_row = HBoxContainer.new()
	_opp_hand_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_opp_hand_row.add_theme_constant_override("separation", 4)
	_opp_hand_row.custom_minimum_size = Vector2(0, 40)
	root.add_child(_opp_hand_row)

	_opp_zone = _make_zone()
	_opp_board = _opp_zone.get_child(0)
	root.add_child(_opp_zone)

	root.add_child(_midline())

	_my_zone = _make_zone()
	_my_board = _my_zone.get_child(0)
	root.add_child(_my_zone)

	var hand_scroll := ScrollContainer.new()
	_hand_scroll = hand_scroll
	# 高度不写死：原来固定 186，而手牌实高 203，纵向滚动又禁止，
	# 牌就被压扁、卡名和描述糊在一起。改成每次刷新手牌时按实际牌高同步（见 _sync_hand_height）。
	hand_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	hand_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	hand_scroll.follow_focus = true
	root.add_child(hand_scroll)
	_hand_row = HBoxContainer.new()
	_hand_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_hand_row.add_theme_constant_override("separation", 6)
	_hand_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hand_scroll.add_child(_hand_row)

	_my_panel = UI.vbox(0)
	root.add_child(_hero_block(_my_panel, true))

	root.add_child(_bottom_bar())
	_build_log_overlay()


## 英雄区：头像 + 名字/学派 + 法力 + 血甲 + 牌库/手牌 + 技能。
## 双方同一套结构，只是对手的手牌用「牌背 + 数字」，避免一边有图一边只有字。
func _hero_block(box: VBoxContainer, mine: bool) -> Control:
	var panel := UI.panel(UI.SIDE, 10, UI.BORDER_SOFT)
	panel.add_theme_stylebox_override("panel", UI.stylebox(UI.SIDE, UI.R_MD,
			UI.BORDER_SOFT, 1, 8))
	panel.custom_minimum_size = Vector2(0, 54)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(box)
	if not mine:
		_opp_wrap = panel
		var btn := Button.new()
		btn.flat = true
		btn.focus_mode = Control.FOCUS_NONE
		btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
		btn.add_theme_stylebox_override("hover", UI.stylebox(Color(1, 1, 1, 0.05), 10))
		btn.add_theme_stylebox_override("pressed", UI.stylebox(Color(1, 1, 1, 0.09), 10))
		btn.pressed.connect(_try_attack_hero)
		panel.add_child(btn)
	return panel


func _midline() -> Control:
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", UI.stylebox(UI.SUNKEN, 8,
			UI.HAIRLINE, 1, 8))
	bar.custom_minimum_size = Vector2(0, 32)
	var row := UI.hbox(10)
	bar.add_child(row)

	_turn_counter = UI.label("", UI.FS_SMALL, UI.TEXT_DIM)
	_turn_counter.custom_minimum_size = Vector2(64, 0)
	row.add_child(_turn_counter)

	_turn_label = UI.label("", UI.FS_SMALL, UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT)
	_turn_label.custom_minimum_size = Vector2(96, 0)
	row.add_child(_turn_label)

	_countdown_label = UI.label("", UI.FS_SMALL, UI.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	_countdown_label.custom_minimum_size = Vector2(34, 0)
	row.add_child(_countdown_label)

	# 燃烧引信：借鉴炉石——时间是「从右往左烧完的绳子」而不是一个干巴巴的数字。
	# 数字保留，引信条跟随剩余时间缩短，烧到头自动结束回合（逻辑不变）。
	_fuse_bar = ProgressBar.new()
	_fuse_bar.min_value = 0.0
	_fuse_bar.max_value = 1.0
	_fuse_bar.value = 1.0
	_fuse_bar.show_percentage = false
	_fuse_bar.fill_mode = ProgressBar.FILL_END_TO_BEGIN
	_fuse_bar.custom_minimum_size = Vector2(120, 9)
	_fuse_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fuse_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_fuse_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fuse_bg := StyleBoxFlat.new()
	fuse_bg.bg_color = Color("#121c28")
	fuse_bg.set_corner_radius_all(4)
	_fuse_bar.add_theme_stylebox_override("background", fuse_bg)
	_fuse_fill = StyleBoxFlat.new()
	_fuse_fill.bg_color = UI.GOLD
	_fuse_fill.set_corner_radius_all(4)
	_fuse_bar.add_theme_stylebox_override("fill", _fuse_fill)
	row.add_child(_fuse_bar)

	_hint = UI.label("", UI.FS_SMALL, UI.TEXT_DIM)
	_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_hint.clip_text = true
	row.add_child(_hint)

	var log_btn := UI.ghost_button(Locale.t("game.battle_log", {}, "Battle log"), UI.FS_SMALL)
	log_btn.custom_minimum_size = Vector2(64, UI.touch_min_h(38))
	log_btn.pressed.connect(_toggle_log)
	row.add_child(log_btn)

	var quit := UI.ghost_button(Locale.t("game.exit", {}, "Quit"), UI.FS_SMALL)
	quit.custom_minimum_size = Vector2(64, UI.touch_min_h(38))
	quit.pressed.connect(_confirm_exit)
	row.add_child(quit)
	return bar


func _bottom_bar() -> Control:
	var row := UI.hbox(8)
	row.custom_minimum_size = Vector2(0, 46)

	_weapon_btn = UI.button(Locale.t("game.weapon_attack", {}, "Weapon"), UI.FS_SMALL)
	_weapon_btn.custom_minimum_size = Vector2(0, UI.touch_min_h(40))
	_weapon_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_weapon_btn.pressed.connect(_on_weapon_attack)
	row.add_child(_weapon_btn)

	# 英雄技能：52px 圆形钮（✦ 金字 + 左上蓝水晶费角标），主操作不再是一条
	# 挤在底栏里的宽文字条；说明放 tooltip，费用与名称在英雄面板行也有。
	_power_btn = Button.new()
	_power_btn.custom_minimum_size = Vector2(52, 52)
	_power_btn.focus_mode = Control.FOCUS_NONE
	_power_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_power_btn.text = "✦"
	_power_btn.add_theme_font_size_override("font_size", UI.FS_H2)
	_power_btn.add_theme_color_override("font_color", UI.GOLD)
	_power_btn.add_theme_color_override("font_hover_color", Color(1.15, 1.08, 0.9))
	_power_btn.add_theme_color_override("font_pressed_color", Color(0.9, 0.85, 0.7))
	_power_btn.add_theme_color_override("font_disabled_color", Color(UI.GOLD, 0.35))
	_power_btn.pressed.connect(_on_hero_power)
	UI.wire_click(_power_btn)
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color("#17324a")
	psb.border_color = UI.GOLD
	psb.set_border_width_all(2)
	psb.set_corner_radius_all(26)
	_power_btn.add_theme_stylebox_override("normal", psb)
	var psb_h := psb.duplicate()
	psb_h.bg_color = Color("#1e4160")
	_power_btn.add_theme_stylebox_override("hover", psb_h)
	var psb_p := psb.duplicate()
	psb_p.bg_color = Color("#122538")
	_power_btn.add_theme_stylebox_override("pressed", psb_p)
	var psb_d := psb.duplicate()
	psb_d.bg_color = Color("#0f1d2c")
	psb_d.border_color = Color(UI.GOLD, 0.3)
	_power_btn.add_theme_stylebox_override("disabled", psb_d)
	# 费用水晶角标
	var pbadge := Panel.new()
	pbadge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pbadge.add_theme_stylebox_override("panel", UI.stylebox(Color("#2f6f9e"), 10, Color("#9cc4e0"), 1, 0))
	pbadge.custom_minimum_size = Vector2(20, 20)
	pbadge.size = Vector2(20, 20)
	pbadge.position = Vector2(52 - 16, -5)
	var pbadge_l := UI.label(str(BattleRules.HERO_POWER_COST), 13, Color("#eaf3fb"), HORIZONTAL_ALIGNMENT_CENTER)
	pbadge_l.position = Vector2(0, 1)
	pbadge_l.size = Vector2(20, 18)
	pbadge.add_child(pbadge_l)
	_power_btn.add_child(pbadge)
	row.add_child(_power_btn)

	_end_btn = UI.primary_button(Locale.t("game.end_turn", {}, "End Turn"))
	_end_btn.custom_minimum_size = Vector2(0, UI.touch_min_h(40))
	_end_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_end_btn.size_flags_stretch_ratio = 1.4
	_end_btn.pressed.connect(_on_end_turn)
	row.add_child(_end_btn)

	_ai_phase_label = UI.label("", UI.FS_TINY, UI.CRIMSON)
	_ai_phase_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_ai_phase_label.visible = false
	row.add_child(_ai_phase_label)

	_pause_btn = UI.ghost_button(Locale.t("game.pause_btn", {}, "Pause"), UI.FS_SMALL)
	_pause_btn.custom_minimum_size = Vector2(62, UI.touch_min_h(40))
	_pause_btn.pressed.connect(_toggle_pause)
	row.add_child(_pause_btn)

	_build_pause_overlay()
	return row


## 暂停遮罩：点一下即可继续（源的交互就是「点遮罩继续」）
func _build_pause_overlay() -> void:
	_pause_overlay = ColorRect.new()
	(_pause_overlay as ColorRect).color = Color(0, 0, 0, 0.55)
	_pause_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_overlay.visible = false
	add_child(_pause_overlay)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_overlay.add_child(center)
	var box := UI.vbox(10)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(box)
	box.add_child(UI.label(Locale.t("game.paused", {}, "Paused"), UI.FS_H2, UI.TEXT,
			HORIZONTAL_ALIGNMENT_CENTER))
	box.add_child(UI.label(Locale.t("game.tap_to_continue", {}, "Tap to continue"),
			UI.FS_SMALL, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
	_pause_overlay.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			_set_paused(false))


func _toggle_pause() -> void:
	_set_paused(not _ai_paused)


func _set_paused(paused: bool) -> void:
	_ai_paused = paused
	if _pause_overlay != null:
		_pause_overlay.visible = paused
	if _pause_btn != null:
		_pause_btn.text = Locale.t("game.continue_btn" if paused else "game.pause_btn", {},
				"Continue" if paused else "Pause")


func _set_ai_phase(text: String) -> void:
	_ai_phase = text
	if _ai_phase_label != null:
		_ai_phase_label.text = text
		_ai_phase_label.visible = text != ""


## AI 暂停时把后续步骤挂住；恢复后从原处继续
func _wait_if_paused() -> void:
	while _ai_paused and not engine.state.is_ended():
		await get_tree().process_frame


func _toggle_log() -> void:
	if _log_overlay == null:
		return
	_log_overlay.visible = not _log_overlay.visible
	if _log_overlay.visible:
		_log_overlay.move_to_front()


## 日志浮层：原来是一块绝对定位的死盒子压在战场上，既挡牌又破坏左右对称
func _build_log_overlay() -> void:
	_log_overlay = Control.new()
	_log_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_log_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_log_overlay.visible = false
	add_child(_log_overlay)

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.05, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_log_overlay.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_log_overlay.add_child(center)

	var panel := UI.panel(UI.PANEL, 14, UI.GOLD_DIM)
	panel.custom_minimum_size = Vector2(320, 0)
	center.add_child(panel)

	var v := UI.vbox(8)
	panel.add_child(v)
	v.add_child(UI.section(Locale.t("game.battle_log", {}, "Battle log")))
	_log_box = UI.vbox(2)
	v.add_child(_log_box)
	var close := UI.ghost_button(Locale.t("common.close", {}, "Close"), UI.FS_SMALL)
	close.pressed.connect(_toggle_log)
	v.add_child(close)


func _confirm_exit() -> void:
	var overlay := Overlay.new()
	# PK 中途退出要付冷却代价（源 AbandonPenalty）：弹窗里先如实告知要等多少秒
	var penalty := 0
	if _pk_flow and not _result_shown:
		penalty = Meta.abandon_seconds_if_now()
	var pk_warn := penalty > 0
	overlay.add_title(Locale.t("game.confirm_exit_pk_title" if pk_warn else "game.confirm_exit_title",
			{}, "Abandon match?" if pk_warn else "Leave the battle?"), UI.FS_H3)
	overlay.body.add_child(UI.label(
			Locale.t("game.confirm_exit_pk_content" if pk_warn else "game.confirm_exit_content",
					{"seconds": str(penalty)}, "Leaving will lose this game's progress."),
			UI.FS_SMALL, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
	var row := UI.hbox(12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var yes := UI.primary_button(Locale.t("game.confirm_exit_action" if pk_warn else "common.confirm",
			{}, "Confirm"))
	yes.custom_minimum_size = Vector2(140, UI.touch_min_h(44))
	yes.pressed.connect(func() -> void:
		overlay.queue_free()
		if pk_warn:
			Meta.record_abandon()
		Router.go("menu"))
	row.add_child(yes)
	var no := UI.button(Locale.t("common.cancel", {}, "Cancel"))
	no.custom_minimum_size = Vector2(140, UI.touch_min_h(44))
	no.pressed.connect(func() -> void: overlay.queue_free())
	row.add_child(no)
	overlay.body.add_child(row)
	add_child(overlay)


## 战场承载面板：常驻的暗色槽。早先只在空场时画槽，出牌后卡牌看着悬在半空。
func _make_zone() -> PanelContainer:
	var zone := PanelContainer.new()
	zone.add_theme_stylebox_override("panel", UI.stylebox(Color(1, 1, 1, 0.018), 12,
			Color(1, 1, 1, 0.045), 1, 4))
	zone.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	zone.custom_minimum_size = Vector2(0, 140)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	row.size_flags_vertical = Control.SIZE_FILL
	zone.add_child(row)
	return zone


## 战场行高：不让两片空地吃掉整屏高度。按可用高度平分，上限 260（约两排随从），
## 剩下的空白留给上下外边距，整块牌桌垂直居中——空场也不会显得「布局空」。
## 飘字/抖动层：必须盖在卡牌之上、遮罩之下
func _make_fx_layer() -> void:
	_fx_layer = Control.new()
	_fx_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fx_layer)
	# 瞄准束：弧形能量线 + 末端箭头（炉石式）。单点直线看不出「我在指着谁」，
	# 弧线 + 箭头让指向有方向感；snap 到合法目标时箭头点亮。
	_aim_line = Line2D.new()
	_aim_line.width = 5.0
	_aim_line.default_color = UI.GOLD
	_aim_line.visible = false
	_aim_line.z_index = 20
	_fx_layer.add_child(_aim_line)
	_aim_arrow = Polygon2D.new()
	_aim_arrow.polygon = PackedVector2Array([
		Vector2(14, 0), Vector2(-8, 8), Vector2(-4, 0), Vector2(-8, -8)])
	_aim_arrow.visible = false
	_aim_arrow.z_index = 21
	_fx_layer.add_child(_aim_arrow)


func _layout_rows() -> void:
	if _opp_board == null or _my_board == null:
		return
	# 固定行（英雄条 / 对手手牌 / 中线 / 手牌 / 操作条）高度不写在常量里，
	# 直接从各自的最小高度求和：改文案或换字体时不会突然把底部顶出屏幕。
	var root := _opp_zone.get_parent() as VBoxContainer
	if root == null:
		return
	var sep := float(root.get_theme_constant("separation"))
	var avail := get_viewport_rect().size.y - 20.0     # 上下各 10 的外边距
	var fixed := sep * float(root.get_child_count() - 1)
	for c in root.get_children():
		if c == _opp_zone or c == _my_zone:
			continue
		var ctl := c as Control
		# 取「当前高度」与「最小高度」的较大者：内容刚建好时 min 还没算完，
		# 只看 min 会把固定行算小，多出来的高度全被两块战场吃掉，底部就被顶出屏幕。
		fixed += maxf(ctl.size.y, ctl.get_combined_minimum_size().y)
	# 下限 50：720p 下两块战场各 50 仍能放出可点的随从；上限 220 是宽屏的视觉天花板
	var bh := clampf((avail - fixed) * 0.5, 50.0, 220.0)
	_opp_zone.custom_minimum_size = Vector2(0, bh)
	_my_zone.custom_minimum_size = Vector2(0, bh)


# ── 绘制 ───────────────────────────────────────────────────

## 引擎侧快照：只取需要做视觉反馈的量，不碰 UI
func _snapshot_state() -> Dictionary:
	var snap := {}
	if engine == null:
		return snap
	for pid in [_my_pid, _opp_pid]:
		var p := engine.state.player(pid)
		if p == null:
			continue
		snap["hero_" + pid] = {"hp": p.health, "armor": p.armor}
		for c in p.board:
			snap[c.uid] = {"atk": c.attack, "hp": c.health, "name": c.name,
					"kw": c.keywords}
	return snap


## 重建前抓屏幕坐标：_refresh_* 会把 CardView 全部重建，飘字只能落在旧位置上
func _collect_anchors() -> Dictionary:
	var out := {}
	if _my_board != null:
		for child in _my_board.get_children():
			if child is CardView and (child as CardView).card != null:
				out[(child as CardView).card.uid] = (child as Control).get_global_rect().get_center()
	if _opp_board != null:
		for child in _opp_board.get_children():
			if child is CardView and (child as CardView).card != null:
				var cv := child as CardView
				out[cv.card.uid] = (child as Control).get_global_rect().get_center()
	if _my_panel != null:
		out["hero_" + _my_pid] = _my_panel.get_global_rect().get_center()
	if _opp_panel != null:
		out["hero_" + _opp_pid] = _opp_panel.get_global_rect().get_center()
	return out


## 飘字：上升 + 淡出，0.9 秒后自删（源 _showDamage 的节奏）
## 伤害/治疗数字：炉石式弹出——先弹性放大，停一拍，再坠落淡出。
## 上飘式（_float_at）留给关键词/状态类信息，数值冲击感交给这一款。
## 事件里的玩家 id → 英雄面板坐标 uid（_fx_pos 只认 hero/my_hero）
func _hero_fx_pos(pid: String) -> Vector2:
	return _fx_pos("hero" if pid == _opp_pid else "my_hero")


func _pop_number(global_pos: Vector2, text: String, col: Color) -> void:
	if _fx_layer == null or global_pos == Vector2.ZERO:
		return
	# 入参是全局坐标，fx_layer 有自己的偏移，必须先转局部（同 _death_burst）
	var pos := _fx_local(global_pos)
	var lb := UI.label(text, UI.FS_H2, col, HORIZONTAL_ALIGNMENT_CENTER)
	lb.position = pos - Vector2(60, 18)
	lb.size = Vector2(120, 32)
	lb.pivot_offset = Vector2(60, 16)
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lb.scale = Vector2(0.5, 0.5)
	_fx_layer.add_child(lb)
	var tw := create_tween()
	tw.tween_property(lb, "scale", Vector2(1.3, 1.3), 0.12) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(lb, "scale", Vector2.ONE, 0.08)
	tw.tween_interval(0.18)
	tw.set_parallel(true)
	tw.tween_property(lb, "position:y", lb.position.y + 22.0, 0.34) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(lb, "modulate:a", 0.0, 0.34).set_delay(0.08)
	tw.chain().tween_callback(lb.queue_free)


func _float_at(pos: Vector2, text: String, col: Color, size: int = UI.FS_H3) -> void:
	if _fx_layer == null:
		return
	var lb := UI.label(text, size, col, HORIZONTAL_ALIGNMENT_CENTER)
	lb.position = pos - Vector2(60, 14)
	lb.size = Vector2(120, 28)
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_layer.add_child(lb)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(lb, "position:y", lb.position.y - 34.0, 0.9) 			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(lb, "modulate:a", 0.0, 0.9).set_delay(0.25)
	tw.chain().tween_callback(lb.queue_free)


## 攻/血变化 → 伤害、治疗、护甲、+X/+Y、死亡标记（源 _diffPlayer 的判定顺序）
func _apply_diff(before: Dictionary, after: Dictionary, anchors: Dictionary) -> void:
	for key in after.keys():
		var now: Dictionary = after[key]
		var prev: Variant = before.get(key)
		var pos: Vector2 = anchors.get(key, Vector2.ZERO)
		if pos == Vector2.ZERO:
			continue
		if key.begins_with("hero_"):
			if prev == null:
				continue
			var dhp: int = int(now.hp) - int(prev.hp)
			if dhp < 0:
				_float_at(pos, str(dhp), UI.CRIMSON)
			elif dhp > 0:
				_float_at(pos, "+%d" % dhp, UI.OK_GREEN)
			var dap: int = int(now.armor) - int(prev.armor)
			if dap != 0:
				_float_at(pos + Vector2(0, 18), "%+d" % dap, Color("#7fa6d9"), UI.FS_BODY)
		else:
			if prev == null:
				_float_at(pos, "✦", UI.GOLD)   # 新召唤
				continue
			var d1: int = int(now.hp) - int(prev.hp)
			if d1 < 0:
				_pop_number(pos, str(d1), UI.CRIMSON)
			elif d1 > 0:
				_pop_number(pos, "+%d" % d1, UI.OK_GREEN)
			var da: int = int(now.atk) - int(prev.atk)
			if da > 0 or d1 > 0:
				_float_at(pos + Vector2(0, -16), "+%d/+%d" % [maxi(da, 0), maxi(d1, 0)],
						UI.GOLD, UI.FS_BODY)
			# 新增关键词：源会飘一次关键词名，否则「获得嘲讽」看起来像没生效
			var kw_new: int = int(now.get("kw", 0)) - int(prev.get("kw", 0))
			if kw_new != 0:
				for kw_name in Enums.KEYWORD_BITS:
					if (kw_new & int(Enums.KEYWORD_BITS[kw_name])) != 0:
						_float_at(pos + Vector2(0, -34),
								Locale.t("basic_card.keyword_%s" % str(kw_name), {},
										str(kw_name).to_upper()), UI.GOLD, UI.FS_TINY)
						break
	for key in before.keys():
		if after.has(key) or key.begins_with("hero_"):
			continue
		var gone: Dictionary = before[key]
		var p2: Vector2 = anchors.get(key, Vector2.ZERO)
		if p2 == Vector2.ZERO:
			continue
		_float_at(p2, "%s †" % str(gone.get("name", "")), Color(1, 1, 1, 0.5), UI.FS_SMALL)


## 攻击抖动：给攻守双方的视图一个短促的横向位移（源 _triggerAttackAnimation 500ms）
## 英雄挨打时整屏震一下（源端 game_screen._shake：伤害越大越明显）
func _shake_screen(damage: int) -> void:
	if damage <= 0 or not bool(SaveData.get_setting("motion", true)):
		return
	var amp := clampf(2.0 + float(damage) * 0.8, 2.0, 10.0)
	var base := position
	var tw := create_tween()
	for i in 3:
		tw.tween_property(self, "position:x", base.x + (amp if i % 2 == 0 else -amp), 0.045)
	tw.tween_property(self, "position:x", base.x, 0.05)


func _shake_uid(uid: String, amp: float = 6.0) -> void:
	var row := _my_board
	for r in [_my_board, _opp_board]:
		if r == null:
			continue
		for child in r.get_children():
			if child is CardView and (child as CardView).card != null 					and (child as CardView).card.uid == uid:
				var ctl := child as Control
				var base := ctl.position
				var tw := create_tween()
				tw.tween_property(ctl, "position:x", base.x + amp, 0.06)
				tw.tween_property(ctl, "position:x", base.x - amp, 0.06)
				tw.tween_property(ctl, "position:x", base.x, 0.06)
				return
	if row == null:
		return


# ── 表现层：指向线 / 冲刺 / 冲击 / 消散 / 回合横幅 ─────────────
# 全部由 _handle_event 触发（本地手操、AI 回合、联机远端共用这一条通路），
# 所以敌我两边的表现规格天然一致，不会出现「对面打我没动画」。

## 延迟执行表现：_after_action 会先重建 UI，动画必须等新卡面就位再演
func _fx_later(delay: float, cb: Callable) -> void:
	if delay <= 0.0:
		cb.call_deferred()
		return
	var timer := get_tree().create_timer(delay, true, false, true)
	timer.timeout.connect(cb)


func _find_card_ctl(uid: String) -> Control:
	for row in [_my_board, _opp_board]:
		if row == null:
			continue
		for child in row.get_children():
			if child is CardView:
				var cv := child as CardView
				if cv.card != null and cv.card.uid == uid:
					return cv
	return null


## uid → 屏幕坐标：随从取卡面中心，英雄取面板中心
func _fx_pos(uid: String) -> Vector2:
	if uid == "hero":
		return _opp_panel.get_global_rect().get_center() if _opp_panel != null else Vector2.ZERO
	if uid == "my_hero":
		return _my_panel.get_global_rect().get_center() if _my_panel != null else Vector2.ZERO
	var ctl := _find_card_ctl(uid)
	if ctl == null:
		return Vector2.ZERO
	return ctl.get_global_rect().get_center()


## 全局坐标 → _fx_layer 局部坐标
func _fx_local(pos: Vector2) -> Vector2:
	if _fx_layer == null:
		return pos
	return pos - _fx_layer.get_global_rect().position


## 攻击指向线：选好攻击者后从牌面拉一条金线到光标，
## 光标落在合法目标上时吸附并加亮（嘲讽规则已过滤）
func _update_aim() -> void:
	if _aim_line == null:
		return
	if _selected_attacker == "" or _ai_busy or engine == null or engine.state.is_ended():
		_aim_line.visible = false
		return
	var from := _fx_pos(_selected_attacker)
	if from == Vector2.ZERO:
		_aim_line.visible = false
		return
	var cursor := get_global_mouse_position()
	var to := cursor
	var snapped := false
	for uid in _attackable_uids():
		var p := _fx_pos(str(uid))
		if p != Vector2.ZERO and p.distance_to(cursor) < 96.0:
			to = p
			snapped = true
			break
	if not snapped and _hero_attackable():
		var hp := _fx_pos("hero")
		if hp != Vector2.ZERO and hp.distance_to(cursor) < 160.0:
			to = hp
			snapped = true
	# 二次贝塞尔弧线：控制点取中点上抬，形成「拉弓」的弓形指向
	var a := _fx_local(from)
	var b := _fx_local(to)
	var mid := (a + b) * 0.5 + Vector2(0, -34.0)
	var pts := PackedVector2Array()
	for i in 13:
		var t := float(i) / 12.0
		pts.append(a.lerp(mid, t).lerp(mid.lerp(b, t), t))
	_aim_line.visible = true
	_aim_line.points = pts
	var live := UI.GOLD if snapped else Color(UI.GOLD.r, UI.GOLD.g, UI.GOLD.b, 0.4)
	_aim_line.default_color = live
	_aim_line.width = 6.0 if snapped else 4.0
	if _aim_arrow != null:
		var last_dir := (pts[pts.size() - 1] - pts[pts.size() - 3]).normalized()
		_aim_arrow.visible = true
		_aim_arrow.position = b
		_aim_arrow.rotation = last_dir.angle()
		_aim_arrow.modulate = live


## 当前可攻击的敌方随从（对方有嘲讽时只剩嘲讽）
func _attackable_uids() -> Array:
	var out: Array = []
	var opp := engine.state.player(_opp_pid)
	if opp == null:
		return out
	var taunt_only := BattleRules.must_attack_taunt(opp)
	for c in opp.board:
		if taunt_only and not c.has(Enums.TAUNT):
			continue
		out.append(c.uid)
	return out


func _hero_attackable() -> bool:
	var opp := engine.state.player(_opp_pid)
	return opp != null and not BattleRules.must_attack_taunt(opp)


## 攻击冲刺：攻方扑向目标再弹回，全程 0.22 秒，不阻塞结算
func _attack_lunge(atk_uid: String, tgt_uid: String) -> void:
	var ctl := _find_card_ctl(atk_uid)
	if ctl == null:
		return
	var here := ctl.get_global_rect().get_center()
	var there := _fx_pos(tgt_uid)
	if there == Vector2.ZERO or here == Vector2.ZERO:
		return
	var dir := (there - here).normalized()
	var reach := minf(here.distance_to(there) * 0.44, 130.0)
	var base := ctl.position
	# 冲刺拖尾：炉石的攻击是一条快速的白色掠影，只有冲出去的瞬间可见
	if _fx_layer != null:
		var trail := Line2D.new()
		trail.points = PackedVector2Array([_fx_local(here), _fx_local(there)])
		trail.width = 10.0
		trail.default_color = Color(1.0, 0.97, 0.88, 0.5)
		trail.z_index = 18
		_fx_layer.add_child(trail)
		var tt := create_tween()
		tt.tween_property(trail, "modulate:a", 0.0, 0.16)
		tt.tween_callback(trail.queue_free)
	var tw := create_tween()
	tw.tween_property(ctl, "position", base + dir * reach, 0.08) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(ctl, "scale", Vector2(1.07, 1.07), 0.08)
	tw.tween_property(ctl, "position", base, 0.14) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	tw.parallel().tween_property(ctl, "scale", Vector2.ONE, 0.14)
	# 目标被撞退一下再弹回（炉石式 knockback）：单独 tween，撞在命中的时刻
	var tgt_ctl := _find_card_ctl(tgt_uid)
	if tgt_ctl != null:
		var tbase := tgt_ctl.position
		var kt := create_tween()
		kt.tween_interval(0.06)
		kt.tween_property(tgt_ctl, "position", tbase + dir * 12.0, 0.06) \
				.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		kt.tween_property(tgt_ctl, "position", tbase, 0.12) \
				.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


## 冲击环：命中瞬间一圈光扩散，颜色区分受伤/治疗
func _impact(pos: Vector2, color: Color, radius: float = 16.0) -> void:
	if _fx_layer == null or pos == Vector2.ZERO:
		return
	var ring := Line2D.new()
	ring.width = 3.0
	ring.default_color = color
	ring.position = _fx_local(pos)
	ring.z_index = 10
	var pts := PackedVector2Array()
	for i in 25:
		var a := TAU * float(i) / 24.0
		pts.append(Vector2(cos(a), sin(a)) * radius)
	ring.points = pts
	_fx_layer.add_child(ring)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(ring, "scale", Vector2(2.7, 2.7), 0.34) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(ring, "modulate:a", 0.0, 0.34)
	tw.chain().tween_callback(ring.queue_free)


## 受击提亮：被点名的那张牌闪一下，配合冲击环定位伤害落点
func _hit_flash(uid: String) -> void:
	var ctl := _find_card_ctl(uid)
	if ctl == null:
		return
	var tw := create_tween()
	tw.tween_property(ctl, "modulate", Color(1.7, 1.55, 1.45), 0.05)
	tw.tween_property(ctl, "modulate", Color.WHITE, 0.2)


## 阵亡消散：碎屑四散，代替原来只有一行「名字 †」的文字提示
func _death_burst(pos: Vector2) -> void:
	if _fx_layer == null or pos == Vector2.ZERO:
		return
	var base := _fx_local(pos)
	# 卡形剪影溶解：灰白卡形原地渐隐上浮，先给出「这张牌没了」的形体记忆
	var ghost := ColorRect.new()
	ghost.size = Vector2(96, 134)
	ghost.pivot_offset = ghost.size * 0.5
	ghost.position = base - ghost.size * 0.5
	ghost.color = Color(0.72, 0.74, 0.78, 0.55)
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_layer.add_child(ghost)
	var gt := create_tween()
	gt.set_parallel(true)
	gt.tween_property(ghost, "position:y", ghost.position.y - 26.0, 0.4) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	gt.tween_property(ghost, "modulate:a", 0.0, 0.4)
	gt.tween_property(ghost, "scale", Vector2(1.12, 1.12), 0.4)
	gt.chain().tween_callback(ghost.queue_free)
	for i in 7:
		var shard := ColorRect.new()
		var sz := randf_range(4.0, 9.0)
		shard.size = Vector2(sz, sz)
		shard.pivot_offset = shard.size * 0.5
		shard.color = UI.GOLD if i % 3 == 0 else Color(0.6, 0.54, 0.45, 0.9)
		shard.position = base - shard.size * 0.5
		shard.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fx_layer.add_child(shard)
		var dir := Vector2(randf_range(-1.0, 1.0), randf_range(-1.25, 0.8)).normalized()
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(shard, "position",
				shard.position + dir * randf_range(28.0, 66.0), 0.44) \
				.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(shard, "rotation", randf_range(-3.4, 3.4), 0.44)
		tw.tween_property(shard, "modulate:a", 0.0, 0.44)
		tw.chain().tween_callback(shard.queue_free)


## 回合横幅：我方金色 / 敌方血红，同一个函数同一套节奏。
## 「玩家回合」与「敌方回合」必须是同一款动画，只换颜色和文案。
func _turn_banner(mine: bool) -> void:
	if _fx_layer == null:
		return
	var vp := get_viewport_rect().size
	var accent := UI.GOLD if mine else UI.BLOOD
	var text := Locale.t("game.banner_you" if mine else "game.banner_enemy", {},
			"YOUR TURN" if mine else "ENEMY TURN")
	var w := minf(vp.x * 0.74, 430.0)
	var box := PanelContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.custom_minimum_size = Vector2(w, 62)
	box.size = Vector2(w, 62)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.07, 0.10, 0.93)
	sb.border_color = accent
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	box.add_theme_stylebox_override("panel", sb)
	var lb := UI.label(text, UI.FS_H2, accent, HORIZONTAL_ALIGNMENT_CENTER)
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	box.add_child(lb)
	_fx_layer.add_child(box)
	var mid := vp.y * 0.40
	box.position = Vector2((vp.x - w) * 0.5, mid - 12.0)
	box.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(box, "modulate:a", 1.0, 0.18)
	tw.parallel().tween_property(box, "position:y", mid, 0.18) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.62)
	tw.tween_property(box, "modulate:a", 0.0, 0.26)
	tw.parallel().tween_property(box, "position:y", mid - 18.0, 0.26)
	tw.tween_callback(box.queue_free)


## 英雄陨落：闪白 + 短暂慢放，给整局一个可感知的终点（0.3 秒内恢复）
func _finisher_flash() -> void:
	if _fx_layer == null:
		return
	var flash := ColorRect.new()
	flash.color = Color(1.0, 0.92, 0.78, 0.0)
	flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_layer.add_child(flash)
	var tw := create_tween()
	tw.tween_property(flash, "color:a", 0.55, 0.06)
	tw.tween_property(flash, "color:a", 0.0, 0.36)
	tw.tween_callback(flash.queue_free)
	Engine.time_scale = 0.35
	var timer := get_tree().create_timer(0.28, true, false, true)
	timer.timeout.connect(func() -> void: Engine.time_scale = 1.0)


func _refresh_all() -> void:
	_fill_hero_panel(_opp_panel, engine.state.player(_opp_pid), false)
	_fill_hero_panel(_my_panel, engine.state.player(_my_pid), true)
	_refresh_opp_hand()
	_refresh_board(_opp_board, engine.state.player(_opp_pid), false)
	_refresh_board(_my_board, engine.state.player(_my_pid), true)
	_refresh_hand()
	_refresh_buttons()
	_refresh_hint()
	_refresh_turn_bar()


## 中线：回合数 + 谁在行动。原来中线只有一句 hint，玩家判断不出打到第几回合
func _refresh_turn_bar() -> void:
	if _turn_counter == null:
		return
	var st := engine.state
	_turn_counter.text = Locale.t("game.turn_no", {"n": maxi(st.turn_number, 1)}, "Turn %d" % maxi(st.turn_number, 1))
	if st.is_ended():
		_turn_label.text = ""
		return
	var mine := st.active_id == _my_pid
	_turn_label.text = Locale.t("game.your_turn", {}, "Your turn") if mine \
			else Locale.t("game.opp_turn", {}, "Opponent's turn")
	_turn_label.modulate = Color(1, 1, 1) if mine else Color(1, 1, 1, 0.55)


func _fill_hero_panel(box: VBoxContainer, p: PlayerState, mine: bool) -> void:
	for child in box.get_children():
		child.queue_free()
	if p == null:
		return
	var class_id := p.hero.class_id if p.hero != null else "neutral"
	var tint := UI.class_color(class_id)

	# 两行结构：第一行只放「头像 + 名字 + 血甲」，第二行一整行小字把学派/牌库/手牌/技能/法力
	# 串成一个可省略的句子。早先是六列横排，窄屏下每列都被挤到互相压字。
	var row := UI.hbox(10)
	row.add_child(_avatar(p, mine))

	var name_line := UI.hbox(8)
	name_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var name_l := UI.label(Locale.hero_name(p.hero), UI.FS_BODY, UI.TEXT)
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_l.clip_text = true
	name_line.add_child(name_l)
	name_line.add_child(UI.badge(str(p.health), 34,
			Color("#7a2a1e") if mine else UI.BLOOD.darkened(0.3), UI.TEXT, UI.FS_SMALL))
	if p.armor > 0:
		name_line.add_child(UI.badge(str(p.armor), 24, Color("#2f4a6b"), UI.TEXT, UI.FS_TINY))
	# 牌库余量徽章：玩家此前只能从元数据小字里看到递减的数字，
	# ≤5 张变红——「后期没牌」要有预警而不是疲劳了才发现。
	var deck_left := p.deck.size()
	var deck_col := Color("#2f4a6b") if deck_left > 5 else Color("#7a2b22")
	var deck_badge := UI.badge(Locale.t("game.deck", {}, "Deck") + " " + str(deck_left),
			72, deck_col, UI.TEXT if deck_left > 5 else Color("#ffb3a7"), UI.FS_TINY)
	name_line.add_child(deck_badge)
	row.add_child(name_line)
	box.add_child(row)

	var info := " · ".join([
		Locale.class_name_of(class_id),
		Locale.hero_kingdom(p.hero),
		"%s %d" % [Locale.t("game.deck", {}, "Deck"), p.deck.size()],
		"%s %d" % [Locale.t("game.hand", {}, "Hand"), p.hand.size()],
		"%s %d/%d" % [Locale.t("game.mana", {}, "Mana"), p.mana, p.max_mana],
		"%s (%d)" % [Locale.hero_power_name(p.hero), BattleRules.HERO_POWER_COST],
	])
	var info_l := UI.label(info, UI.FS_SMALL, UI.GOLD_DIM if not mine else UI.TEXT_DIM)
	info_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info_l.clip_text = true
	info_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(info_l)

	# 法力水晶：宽度够（平板/横屏）才画 10 颗，手机上一律用上面的 x/y 文字，避免挤成一排竖条
	if get_viewport_rect().size.x >= 620:
		var pips := UI.hbox(3)
		for i in BattleRules.MAX_MANA:
			var pip := Panel.new()
			var col := Color("#1b2733")
			if i < p.mana:
				col = Color("#4a9dd6") if mine else Color("#3a6f96")
			elif i < p.max_mana:
				col = Color("#1c3a52")
			pip.add_theme_stylebox_override("panel", UI.stylebox(col, UI.R_SM))
			pip.custom_minimum_size = Vector2(10, 8)
			pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pips.add_child(pip)
		box.add_child(pips)


func _avatar(p: PlayerState, mine: bool) -> Control:
	var class_id := p.hero.class_id if p.hero != null else "neutral"
	var tint := UI.class_color(class_id)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel",
			UI.stylebox(Color(tint, 0.18), 6, Color(tint.lightened(0.2), 0.85), 1, 1))
	# 同样是 2:3 立绘，方框会裁脸，改竖框
	frame.custom_minimum_size = Vector2(30, 40)
	frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var face := TextureRect.new()
	var tex := Database.hero_texture(p.hero.id) if p.hero != null else null
	if tex != null:
		face.texture = tex
	face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	face.clip_contents = true
	face.modulate = Color(1, 1, 1) if mine else Color(0.82, 0.8, 0.82)
	frame.add_child(face)
	return frame


## 对手手牌：只画牌背，数量与手牌区一一对应；对手没牌时留一行提示，版面高度不跳
func _refresh_opp_hand() -> void:
	for child in _opp_hand_row.get_children():
		child.queue_free()
	var opp := engine.state.player(_opp_pid)
	if opp == null:
		return
	var n := opp.hand.size()
	if n == 0:
		_opp_hand_row.add_child(UI.label(Locale.t("game.no_cards", {}, "No cards"),
				UI.FS_TINY, Color(1, 1, 1, 0.14)))
		return
	for i in n:
		# 卡背外观：玩家在商店买/换的卡背就显示在这里（对手看你的手牌就是这个样子）
		var back := CardBackView.new()
		back.setup(Meta.cardback, Vector2(28, 39))
		back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_opp_hand_row.add_child(back)


## 已见过的场上随从 uid（按玩家分）。棋盘每次整块重建，
## 靠它区分「新召唤」与「原本就在」，只给新召唤做入场动效。
var _board_seen: Dictionary = {}
var _board_ready := false

func _refresh_board(row: HBoxContainer, p: PlayerState, mine: bool) -> void:
	for child in row.get_children():
		child.queue_free()
	if p == null:
		return
	if p.board.is_empty():
		# 空场也要把「首轮建好了」标上：开局两边都是空场，
		# 若只在有牌的路径里置位，第一次召唤永远等不到入场动效。
		_board_ready = true
		var text := Locale.t("game.my_board_empty" if mine else "game.enemy_board_empty", {},
				"Your board is empty" if mine else "Enemy board is empty")
		# 0.16 的灰字在深底上近乎不可见；提亮到 0.35，
		# 我方回合空场再用金色缓慢呼吸提示「这里可以下牌」。
		var empty := UI.label(text, UI.FS_SMALL, Color(1, 1, 1, 0.35), HORIZONTAL_ALIGNMENT_CENTER)
		empty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		if mine and engine.is_my_turn(_my_pid) and not _ai_busy:
			empty.add_theme_color_override("font_color", Color(UI.GOLD, 0.75))
			if bool(SaveData.get_setting("motion", true)):
				var pt := empty.create_tween().set_loops()
				pt.tween_property(empty, "modulate:a", 0.55, 0.9) \
						.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
				pt.tween_property(empty, "modulate:a", 1.0, 0.9) \
						.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		row.add_child(empty)
		return
	var board_size := _board_size_for(p.board.size())
	for c in p.board:
		var view := CardView.new()
		view.setup(c, "board", false)   # 场上牌不显示描述：100 宽的牌塞描述会糊成一团
		view.resize_to(board_size)
		# 不加这行的话 HBox 会把卡牌纵向拉满整行（199 高），牌面被撑成长条
		view.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var attackable := false
		if _selected_attacker != "" and not mine:
			attackable = not BattleRules.must_attack_taunt(engine.state.opponent_of(_my_pid)) \
					or c.has(Enums.TAUNT)
		view.targetable = _pending_targets.has(c.uid) or attackable
		view.selected = mine and _selected_attacker == c.uid
		view.playable = not (mine and engine.is_my_turn(_my_pid) and not c.can_attack())
		view.clicked.connect(func(uid: String) -> void: _on_board_clicked(uid, mine))
		row.add_child(view)
		# 新召唤入场：从 88% 弹到原大小 + 淡入。
		# 之前出牌只有居中一行牌名飘字，牌落到场上没有任何空间连续性
		# （技能要求「continuity over teleportation」）。
		var seen: Dictionary = _board_seen.get(str(p.id), {})
		if _board_ready and not seen.has(c.uid):
			view.pivot_offset = board_size * 0.5
			view.scale = Vector2(0.88, 0.88)
			view.modulate.a = 0.0
			var tw := create_tween()
			tw.set_parallel(true)
			tw.tween_property(view, "scale", Vector2.ONE, 0.18) \
					.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tw.tween_property(view, "modulate:a", 1.0, 0.12)
			# 动画结束才记「见过」：一次动作里棋盘可能被重建两次，
			# 第二遍会换成新节点 —— 提前标记的话入场动画就再也不播了。
			tw.chain().tween_callback(func() -> void:
				var s2: Dictionary = _board_seen.get(str(p.id), {})
				s2[c.uid] = true
				_board_seen[str(p.id)] = s2)
		elif not seen.has(c.uid):
			seen[c.uid] = true
			_board_seen[str(p.id)] = seen
	if not _board_ready:
		_board_ready = true


func _refresh_hand() -> void:
	for child in _hand_row.get_children():
		child.queue_free()
	var me := engine.state.player(_my_pid)
	if me == null:
		return
	if me.hand.is_empty():
		var empty := UI.label(Locale.t("game.hand_empty", {}, "No cards in hand"),
				UI.FS_SMALL, Color(1, 1, 1, 0.16), HORIZONTAL_ALIGNMENT_CENTER)
		empty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_hand_row.add_child(empty)
		return
	var hand_size := _hand_size_for(me.hand.size())
	_sync_hand_height(hand_size.y)
	# 牌窄到 110 以下时不再画规则描述：手机上那行字实际只有 4~5px，
	# 既看不清又挤掉卡名与身材。场上牌同样是这个理由关掉描述。
	var show_desc := hand_size.x >= 110.0
	for c in me.hand:
		var view := CardView.new()
		view.setup(c, "hand", show_desc)
		view.resize_to(hand_size)
		view.mana_available = me.mana if engine.is_my_turn(_my_pid) else -1
		view.playable = engine.can_play(_my_pid, c) or _selected_card_uid == c.uid
		view.selected = _selected_card_uid == c.uid
		view.clicked.connect(_on_hand_clicked)
		_hand_row.add_child(view)


## 手牌区最多能用多高（同一份预算，供尺寸计算和高度同步共用）。
## 预算 = 顶部对手面板 + 状态条 + 底部英雄面板 + 操作栏 + 牌底呼吸位。
func _hand_max_height() -> float:
	return maxf(get_viewport_rect().size.y - 236.0, 120.0)

## 手牌区高度 = 当前手牌实高 + 2（描边/阴影余量）。
##
## 为什么要动态算：牌高随「手牌张数」变化（张数少→牌宽→牌高），
## 固定值要么裁掉牌底，要么在 720 高屏幕上把底部操作栏挤出画面。
## 同时给一个上限：不能被手牌吃掉整屏，底部 End Turn 永远可见。
func _sync_hand_height(card_h: float) -> void:
	if _hand_scroll == null or not is_instance_valid(_hand_scroll):
		return
	# 用视口高度而不是 self.size.y：_refresh_hand 在首帧就会调用，
	# 那时本节点可能还没被父容器量过（size.y 偏小/为 0），
	# 上限算大 → 手牌把底部 End Turn 挤出画面（720 高时必然复现）。
	var max_h: float = _hand_max_height()
	# +10 给「牌底到英雄面板」留出呼吸位，否则牌像直接贴在面板上
	var want := minf(card_h + 10.0, max_h)
	if absf(_hand_scroll.custom_minimum_size.y - want) > 0.5:
		_hand_scroll.custom_minimum_size = Vector2(0, want)

## 手牌尺寸：竖屏 700 逻辑宽塞 10 张 126 宽的牌会溢出，按「可用宽度 / 张数」反算，
## 下限 66 宽（再小就认不出立绘），上限保持设计稿 126。
func _hand_size_for(n: int) -> Vector2:
	var vw := get_viewport_rect().size.x - 40.0
	var visible := clampi(n, 1, 6)
	var w := clampf((vw - 6.0 * float(visible - 1)) / float(visible), 92.0, 126.0)
	# 1.412 是旧比例（比原图 0.67 宽），插画只能占一半宽度。
	# 改成 1.613（= 1/0.62）贴合卡面原图比例，立绘能占满卡宽。
	var h: float = round(w * 1.613)
	# 高度也必须参与约束 —— 原来只按宽度算，720 高屏幕上算出 203 高的牌，
	# 而实际能给手牌区的高度只有约 190，牌就被压扁（卡名/描述糊在一起）。
	# 这里用「手牌区可用高度」反推最大牌宽，宽高同时满足才算放得下。
	var avail_h: float = _hand_max_height() - 10.0
	if h > avail_h:
		w = clampf(float(int(avail_h / 1.613)), 72.0, 126.0)
		h = round(w * 1.613)
	return Vector2(w, h)


## 随从尺寸：同样按可用宽度反算，最多 7 张
func _board_size_for(n: int) -> Vector2:
	var vw := maxf(size.x, get_viewport_rect().size.x) - 36.0
	var w := clampf((vw - 8.0 * float(maxi(n, 1) - 1)) / float(maxi(n, 1)), 50.0, 108.0)
	return Vector2(w, round(w * 1.32))


func _refresh_buttons() -> void:
	var my_turn := engine.is_my_turn(_my_pid)
	var me := engine.state.player(_my_pid)
	if _end_btn != null:
		_end_btn.disabled = not my_turn or _ai_busy
	if _power_btn != null:
		# 圆形钮文字恒为 ✦；选目标态用描边变红 + 中线提示表达，
		# 说明文案（技能名+费用）放 tooltip，避免覆盖布局。
		var me0 := engine.state.player(_my_pid)
		_power_btn.tooltip_text = "%s · %s %d" % [
			Locale.hero_power_name(me0.hero) if me0 != null and me0.hero != null else "",
			Locale.t("game.mana", {}, "Mana"), BattleRules.HERO_POWER_COST]
		if _power_targeting:
			_power_btn.text = "⊙"
			_hint.text = Locale.t("game.select_target", {}, "Select a target...")
		else:
			_power_btn.text = "✦"
		_power_btn.disabled = not engine.can_use_hero_power(_my_pid) or _ai_busy
	if _weapon_btn != null:
		var has_weapon := me != null and me.weapon != null
		_weapon_btn.visible = has_weapon
		_weapon_btn.disabled = not has_weapon or not my_turn or _ai_busy or \
				me.weapon.has_attacked_this_turn or \
				BattleRules.must_attack_taunt(engine.state.opponent_of(_my_pid))
		if has_weapon:
			_weapon_btn.text = "%d/%d" % [me.weapon.attack, me.weapon.health]
	if _turn_label != null:
		if engine.state.is_ended():
			_turn_label.text = ""
		elif my_turn:
			_turn_label.text = Locale.t("game.your_turn", {}, "Your Turn")
		else:
			_turn_label.text = Locale.t("game.opponent_turn", {}, "Opponent's Turn")


func _refresh_hint() -> void:
	if _hint == null:
		return
	if engine.state.is_ended():
		_hint.text = ""
		return
	if not _pending_targets.is_empty():
		_hint.text = Locale.t("game.choose_target", {}, "Choose a target")
	elif _selected_attacker != "":
		_hint.text = Locale.t("game.choose_attack_target", {}, "Choose an attack target")
	elif engine.state.has_discover():
		_hint.text = Locale.t("game.discover", {}, "Choose a card")
	else:
		_hint.text = ""


func _log(text: String) -> void:
	if text == "":
		return
	_log_lines.append(text)
	while _log_lines.size() > 8:
		_log_lines.pop_front()
	if _log_box == null:
		return
	for child in _log_box.get_children():
		child.queue_free()
	for line in _log_lines:
		var l := UI.label(line, UI.FS_TINY, UI.TEXT_DIM)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_log_box.add_child(l)


# ── 交互：出牌 / 攻击 ──────────────────────────────────────

func _on_hand_clicked(uid: String) -> void:
	if _ai_busy or not engine.is_my_turn(_my_pid):
		return
	var me := engine.state.player(_my_pid)
	var card := me.find_in_hand(uid)
	if card == null:
		return

	if _selected_card_uid == uid:
		_clear_selection()
		return

	if not engine.can_play(_my_pid, card):
		if card.cost > me.mana:
			_log(Locale.t("game.mana_insufficient", {"cost": card.cost, "mana": me.mana},
					"Not enough mana!"))
		elif card.is_minion() and me.is_board_full():
			_log(Locale.t("game.board_full", {"max": BattleRules.MAX_BOARD}, "Board is full!"))
		elif card.is_spell():
			_log(Locale.t("game.spell_condition_failed", {}, "Condition not met"))
		else:
			_log(Locale.t("game.invalid_target", {}, "Invalid target"))
		return

	var kind := EffectTable.spell_target_kind(card.base_id)
	if kind == "none":
		_play(uid, "")
		return

	_selected_card_uid = uid
	_selected_attacker = ""
	_pending_targets = engine.valid_targets(_my_pid, card)
	if _pending_targets.is_empty():
		_clear_selection()
		_log(Locale.t("game.invalid_target", {}, "Invalid target"))
		return
	_refresh_all()


func _play(uid: String, target: String) -> void:
	if not engine.play_card(_my_pid, uid, target):
		return
	_send("play", {"uid": uid, "target": target})
	_clear_selection()
	_after_action()


func _on_board_clicked(uid: String, mine: bool) -> void:
	if _ai_busy or engine.state.is_ended():
		return

	if _power_targeting:
		var me_p := engine.state.player(_my_pid)
		var side := _power_target_side(me_p.hero.skill) if me_p.hero != null else ""
		if side == ("mine" if mine else "enemy"):
			# _cast_power 内部已收尾（含 _after_action），这里不要再调
			_cast_power(uid)
		else:
			_log(Locale.t("game.invalid_target", {}, "Invalid target"))
		return

	if not _pending_targets.is_empty() and _pending_targets.has(uid):
		_play(_selected_card_uid, uid)
		return

	if mine:
		if not engine.is_my_turn(_my_pid):
			return
		var me := engine.state.player(_my_pid)
		var minion := me.find_in_board(uid)
		if minion != null and minion.can_attack():
			_selected_attacker = "" if _selected_attacker == uid else uid
			_selected_card_uid = ""
			_pending_targets.clear()
			_refresh_all()
			return
		_clear_selection()
		return

	if _selected_attacker != "":
		_do_attack(uid)
	else:
		_refresh_all()


func _do_attack(target_uid: String) -> void:
	var attacker := _selected_attacker
	if attacker == "":
		return
	_selected_attacker = ""
	_pending_targets.clear()
	if engine.attack(_my_pid, attacker, target_uid):
		_send("attack", {"attacker": attacker, "target": target_uid})
	else:
		_log(Locale.t("game.invalid_target", {}, "Invalid target"))
	_after_action()


func _try_attack_hero() -> void:
	if _selected_attacker == "" or _ai_busy:
		return
	# 对方场上有嘲讽时必须先解随从，源里就是这条提示。
	# 只写进战斗日志玩家根本看不到——必须同时亮在中线上。
	if BattleRules.must_attack_taunt(engine.state.opponent_of(_my_pid)):
		var taunt_tip := Locale.t("game.taunt_required", {}, "Taunt first")
		_log(taunt_tip)
		_hint.text = taunt_tip
		return
	_do_attack("hero")


func _on_weapon_attack() -> void:
	if _ai_busy or not engine.is_my_turn(_my_pid):
		return
	if engine.weapon_attack(_my_pid):
		_send("weapon", {})
	_after_action()


func _clear_selection() -> void:
	_selected_card_uid = ""
	_power_targeting = false
	_selected_attacker = ""
	_pending_targets.clear()
	_refresh_all()


func _on_hero_power() -> void:
	if _ai_busy or not engine.is_my_turn(_my_pid):
		return

	# 再点一次 = 退出选目标（源端同一分支里把 interactionMode 置回 none）
	if _power_targeting:
		_power_targeting = false
		_refresh_all()
		return

	var me := engine.state.player(_my_pid)
	if me.hero == null:
		return

	# 源端 _heroPowerNeedsTarget：增伤/控制/削弱三类必须点随从，场上有合法目标才能进选目标态
	var side := _power_target_side(me.hero.skill)
	if side != "" and not engine.state.player(_my_pid if side == "mine" else _opp_pid).board.is_empty():
		if me.mana < BattleRules.HERO_POWER_COST:
			_log(Locale.t("game.mana_insufficient_hero_power",
					{"cost": str(BattleRules.HERO_POWER_COST)}, "Not enough mana"))
			_after_action()
			return
		_power_targeting = true
		_selected_attacker = ""
		_selected_card_uid = ""
		_pending_targets.clear()
		_refresh_all()
		return

	_cast_power("")


## 英雄技能需要选目标的一侧；返回 "" 表示无需选目标
func _power_target_side(skill: String) -> String:
	match skill:
		Enums.SKILL_BUFF:
			return "mine"
		Enums.SKILL_CONTROL, Enums.SKILL_DEBUFF:
			return "enemy"
	return ""


func _cast_power(target: String) -> void:
	_power_targeting = false
	if engine.use_hero_power(_my_pid, target):
		Audio.play_sfx("power")
		# 每局第一次成功使用技能时播一句台词，避免每次都响
		if not _power_line_played:
			_power_line_played = true
			var me_p := engine.state.player(_my_pid)
			if me_p != null and me_p.hero != null:
				Audio.play_voice(str(me_p.hero.id), "power")
		_send("power", {"target": target})
	else:
		var cur := engine.state.player(_my_pid)
		if cur != null and cur.mana < BattleRules.HERO_POWER_COST:
			_log(Locale.t("game.mana_insufficient_hero_power",
					{"cost": str(BattleRules.HERO_POWER_COST)}, "Not enough mana"))
	_after_action()


func _on_end_turn() -> void:
	if _ai_busy or not engine.is_my_turn(_my_pid):
		return
	_clear_selection()
	_record_turn_observation()
	engine.end_turn(_my_pid)
	_send("end", {})
	_after_action()
	if not engine.state.is_ended() and not _online:
		_ai_turn()


# ── 联机：动作中继 ─────────────────────────────────────────

## 提交本地动作。seq 用毫秒时间戳，天然单调且两端几乎不可能撞号
## （服务端只按 seq 过滤，撞号会丢动作）。
func _send(type: String, data: Dictionary) -> void:
	if not _online or _match_id == "":
		return
	_seq = maxi(_seq + 1, int(Time.get_unix_time_from_system() * 1000.0))
	var seq := _seq
	Api.submit_action(_match_id, seq, {"type": type, "data": data})


func _start_poll() -> void:
	_poll_timer = Timer.new()
	_poll_timer.wait_time = 0.5
	_poll_timer.autostart = true
	_poll_timer.timeout.connect(_poll_once)
	add_child(_poll_timer)


func _poll_once() -> void:
	if _poll_busy or not _online or _match_id == "":
		return
	_poll_busy = true
	var actions: Array = await Api.poll_actions(_match_id, _seen_seq)
	_poll_busy = false
	if actions.is_empty():
		return
	actions.sort_custom(func(a, b): return int(a.get("seq", 0)) < int(b.get("seq", 0)))
	for raw in actions:
		var seq := int(raw.get("seq", 0))
		if seq <= _seen_seq:
			continue
		_seen_seq = seq
		if str(raw.get("odID", "")) == Api.player_id:
			continue   # 自己的动作本地已经演化过
		var action: Dictionary = raw.get("action", {})
		_apply_remote(str(action.get("type", "")), action.get("data", {}))


## 应用对手动作：直接在同一份确定性引擎上重放，不做状态传输。
func _apply_remote(type: String, data: Dictionary) -> void:
	if engine == null:
		return
	match type:
		"start":
			pass                      # seed 已在建局时用过
		"begin":
			if engine.state.phase == Enums.PHASE_MULLIGAN:
				engine.start_battle()
		"play":
			engine.play_card(_opp_pid, str(data.get("uid", "")), str(data.get("target", "")))
		"attack":
			engine.attack(_opp_pid, str(data.get("attacker", "")), str(data.get("target", "")))
		"weapon":
			engine.weapon_attack(_opp_pid)
		"power":
			engine.use_hero_power(_opp_pid, str(data.get("target", "")))
		"end":
			engine.end_turn(_opp_pid)
		"concede":
			engine.end_turn(_opp_pid)
		_:
			return
	_after_action()


## 客机等主机的 seed：最多等 20 秒，超时按 0 处理（会各打各的，不该发生）
func _wait_for_seed() -> void:
	var overlay := ColorRect.new()
	overlay.color = Color(0.02, 0.03, 0.05, 0.92)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(overlay)
	_sync_label = UI.label(Locale.t("matchmaking.syncing", {}, "Synchronizing match..."),
			UI.FS_H3, UI.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	_sync_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sync_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_sync_label)
	var waited := 0.0
	while _remote_seed == 0 and waited < 20.0:
		await get_tree().create_timer(0.5).timeout
		waited += 0.5
		var actions: Array = await Api.poll_actions(_match_id, _seen_seq)
		for raw in actions:
			var seq := int(raw.get("seq", 0))
			if seq <= _seen_seq:
				continue
			_seen_seq = seq
			var action: Dictionary = raw.get("action", {})
			if str(action.get("type", "")) == "start":
				_remote_seed = int(action.get("data", {}).get("seed", 0))
	overlay.queue_free()
	if _sync_label != null:
		_sync_label.queue_free()
		_sync_label = null


# ── AI 回合 ────────────────────────────────────────────────

func _ai_turn() -> void:
	if _online or ai == null:
		return
	_ai_busy = true
	_refresh_buttons()
	_set_ai_phase(Locale.t("game.ai_starting", {}, "AI thinking..."))
	await _wait_if_paused()
	var guard := 0
	while guard < 40 and engine.is_my_turn(_opp_pid) and not engine.state.is_ended():
		guard += 1
		_set_ai_phase(Locale.t("game.ai_playing", {}, "AI playing..."))
		var acted := ai.step(_opp_pid)
		_after_action()
		if engine.state.is_ended() or not acted:
			break
		await get_tree().create_timer(0.42).timeout
		await _wait_if_paused()
	if engine.is_my_turn(_opp_pid) and not engine.state.is_ended():
		engine.end_turn(_opp_pid)
		_after_action()
	_ai_busy = false
	_set_ai_phase("")
	_refresh_all()


# ── 事件 → 动画 / 日志 ─────────────────────────────────────

func _after_action() -> void:
	var anchors := _collect_anchors()
	var events := engine.state.drain_events()
	for ev in events:
		_handle_event(ev)
	_refresh_all()
	# 视图重建后再做差分，飘字落在重建前的坐标上
	var now := _snapshot_state()
	_apply_diff(_snapshot, now, anchors)
	_snapshot = now
	if engine.state.is_ended() and not _result_shown:
		_show_result()
	elif engine.state.has_discover():
		_show_discover()


func _handle_event(ev: Dictionary) -> void:
	match str(ev.get("type", "")):
		"attack":
			# 攻击日志统一走事件：本地与 AI 都会触发，避免在手点逻辑里重复记一遍
			var who := str(ev.get("player", ""))
			var atk_uid := str(ev.get("attacker", ""))
			var tgt_uid := str(ev.get("target", ""))
			Audio.play_sfx("attack_sword", 0.07)
			# 冲刺与抖动都要等 _refresh_all 重建完再演，否则动的是一批即将释放的旧节点
			_fx_later(0.0, func() -> void:
				_attack_lunge(atk_uid, tgt_uid)
				_shake_uid(atk_uid)
				if tgt_uid != "hero":
					_shake_uid(tgt_uid, 4.0))
			_fx_later(0.1, func() -> void:
				_impact(_fx_pos(tgt_uid), UI.CRIMSON, 15.0))
			var atk_name := _name_for_uid(atk_uid)
			if who == _my_pid:
				_log(Locale.t("game.log_attack", {"attacker": atk_name,
						"target": _name_for_uid(str(ev.get("target", "")))}, ""))
				# 随从互殴才算一次「交换」；打英雄只是走脸，不计
				if atk_uid != "weapon" and tgt_uid != "hero":
					_turn_trades_made += 1
					_trade_targets.append(tgt_uid)
			else:
				if _ai_busy:
					_set_ai_phase(Locale.t("game.ai_attacking", {}, "AI attacking..."))
				_log(Locale.t("game.log_ai_attack", {"attacker": atk_name}, ""))
		"play":
			Audio.play_sfx("play_card", 0.09)
			var card_base := str(ev.get("card", ""))
			# 出牌时飘一次牌名（源 _showFloatingText(card.lname)），落在中线附近
			var vp := get_viewport_rect().size
			_float_at(Vector2(vp.x * 0.5, vp.y * 0.52),
					Locale.t("card.%s.name" % card_base, {}, card_base), UI.TEXT, UI.FS_BODY)
			var card_name := Locale.t("card.%s.name" % card_base, {}, str(ev.get("name", "")))
			_log(Locale.t("game.log_play_card", {"name": card_name, "cost": _cost_of(card_base)},
					"Played %s" % card_name))
			if str(ev.get("player", "")) == _my_pid:
				var tmpl := Database.template(card_base)
				if tmpl != null:
					Meta.report("card", 1, {"owner": tmpl.owner})
					# 按卡牌类型分开计数，供 spell / weapon / minion 类每日任务使用
					if tmpl.is_spell():
						Meta.report("spell", 1)
					elif tmpl.is_weapon():
						Meta.report("weapon", 1)
					elif tmpl.is_minion():
						Meta.report("minion", 1)
		"damage":
			var dmg_uid := str(ev.get("uid", ""))
			var dmg_pos := _fx_pos(dmg_uid)
			Audio.play_sfx("attack_hit", 0.12)
			_fx_later(0.06, func() -> void:
				_hit_flash(dmg_uid)
				_impact(dmg_pos, UI.CRIMSON, 12.0))
			_pop_number(dmg_pos, "-%d" % int(ev.get("amount", 0)), UI.BLOOD)
			if str(ev.get("player", "")) != _my_pid:
				_damage_dealt += int(ev.get("amount", 0))
				Meta.report("damage", int(ev.get("amount", 0)))
		"hero_damage":
			var hd_pid := str(ev.get("player", ""))
			Audio.play_sfx("damage_heavy", 0.05)
			_shake_screen(int(ev.get("amount", 0)))
			if hd_pid == _my_pid:
				Haptics.heavy()
			_fx_later(0.02, func() -> void:
				_impact(_fx_pos("my_hero" if hd_pid == _my_pid else "hero"), UI.BLOOD, 24.0))
			_float_hero(hd_pid, "-%d" % int(ev.get("amount", 0)), UI.BLOOD)
			if str(ev.get("player", "")) != _my_pid:
				_damage_dealt += int(ev.get("amount", 0))
				Meta.report("damage", int(ev.get("amount", 0)))
		"heal":
			_pop_number(_hero_fx_pos(str(ev.get("player", ""))),
				"+%d" % int(ev.get("amount", 0)), UI.OK_GREEN)
		"heal_minion":
			_pop_number(_fx_pos(str(ev.get("uid", ""))),
					"+%d" % int(ev.get("amount", 0)), UI.OK_GREEN)
		"death":
			var gone_uid := str(ev.get("uid", ""))
			# 我发起的交换里对方随从真死了 → 这一次算「赚」
			if str(ev.get("player", "")) != _my_pid and _trade_targets.has(gone_uid):
				_turn_trades_won += 1
				_trade_targets.erase(gone_uid)
			var gone_pos := _fx_pos(gone_uid)
			Audio.play_sfx("death", 0.1)
			_fx_later(0.08, func() -> void: _death_burst(gone_pos))
			_log("✗ " + str(ev.get("name", "")))
			# 死的是对手的随从，就算我一次击杀（每日任务 q_kill_15 依赖这个）
			if str(ev.get("player", "")) != _my_pid:
				Meta.report("kill", 1)
		"hero_dead":
			Audio.play_sfx("hero_death")
			_finisher_flash()
		"weapon_break":
			Audio.play_sfx("death", 0.18)
		"draw":
			if str(ev.get("player", "")) == _my_pid:
				Audio.play_sfx("draw", 0.1)
				Meta.report("draw", 1)
		"fatigue":
			_pop_number(_hero_fx_pos(str(ev.get("player", ""))),
				"-%d" % int(ev.get("amount", 0)), UI.BLOOD)
			# 牌库抽空第一次掉血时点明原因——否则玩家只看到莫名掉血
			if not _fatigue_warned:
				_fatigue_warned = true
				# 用 toast：_hint 会被 _refresh_hint 每次刷新覆盖
				_battle_toast(Locale.t("game.deck_empty_warn", {},
						"Deck is empty! Fatigue damage each turn"))
		"hero_power":
			_log(Locale.t("game.log_hero_power", {"skill": str(ev.get("name", ""))},
					"Hero Power"))
			if str(ev.get("player", "")) == _my_pid:
				Meta.report("hero_power", 1)
		"combo":
			_log("★ " + str(ev.get("name", "")))
		"turn_start":
			var mine := str(ev.get("player", "")) == _my_pid
			if mine:
				_begin_turn_tracking()
			Audio.play_sfx("turn_you" if mine else "turn_enemy")
			_fx_later(0.0, func() -> void: _turn_banner(mine))
			_log(Locale.t("game.your_turn" if mine else "game.opponent_turn", {},
					"Your Turn" if mine else "Opponent's Turn"))
		"resonance":
			_log("✧ resonance")
		_:
			pass


## 玩家回合开始：记下本回合可用法力作为「花了多少」的基准，并清空交换计数
func _begin_turn_tracking() -> void:
	var p := engine.state.player(_my_pid)
	_turn_mana_at_start = p.mana if p != null else 0
	_turn_trades_made = 0
	_turn_trades_won = 0
	_trade_targets.clear()


## 落账本回合决策质量：花费 = 起始法力 - 结束剩余法力（夹在 0..起始）
func _record_turn_observation() -> void:
	var p := engine.state.player(_my_pid)
	if p == null:
		return
	var spent := clampi(_turn_mana_at_start - p.mana, 0, _turn_mana_at_start)
	Meta.record_skill_turn({
		"mana_available": _turn_mana_at_start,
		"mana_spent": spent,
		"trades_made": _turn_trades_made,
		"trades_won": _turn_trades_won,
	})
	_turn_trades_made = 0
	_turn_trades_won = 0
	_trade_targets.clear()


## uid → 显示名（英雄/武器/场上随从）
func _name_for_uid(uid: String) -> String:
	if uid == "weapon":
		return Locale.t("game.weapon_attack", {}, "Weapon")
	if uid == "hero":
		var opp := engine.state.player(_opp_pid)
		if opp != null and opp.hero != null:
			return opp.hero.name
		return uid
	for pid in [_my_pid, _opp_pid]:
		var p := engine.state.player(pid)
		if p == null:
			continue
		var c := p.find_in_board(uid)
		if c != null:
			return c.name
	return uid


func _cost_of(base_id: String) -> int:
	var t := Database.template(base_id)
	return t.cost if t != null else 0


func _float_on(uid: String, text: String, color: Color) -> void:
	if uid == "":
		return
	for row in [_opp_board, _my_board]:
		for child in row.get_children():
			if child is CardView and child.card != null and child.card.uid == uid:
				_spawn_float(text, color, child.get_global_rect().get_center())
				return


func _float_hero(pid: String, text: String, color: Color) -> void:
	var view_size := get_rect().size
	if view_size.x < 8.0:
		view_size = Vector2(AppConfig.DESIGN_SIZE)
	var y := 100.0 if pid == _opp_pid else view_size.y - 200.0
	_spawn_float(text, color, Vector2(view_size.x * 0.5, y))


func _spawn_float(text: String, color: Color, at: Vector2) -> void:
	var l := UI.label(text, UI.FS_H2, color, HORIZONTAL_ALIGNMENT_CENTER)
	l.custom_minimum_size = Vector2(120, 0)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.position = at - Vector2(60, 20)
	add_child(l)
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(l, "position:y", l.position.y - 46, 0.8)
	tween.tween_property(l, "modulate:a", 0.0, 0.8)
	tween.chain().tween_callback(func() -> void: l.queue_free())


## 联机结算：本地先记账，再把胜负交给正式后台算 ELO 与段位，
## 服务端返回值覆盖本地分（以服务端为权威，避免两头各算一套）。
func _report_online_result(won: bool, draw: bool) -> void:
	if draw:
		return
	# 【RK-03 / RK-14 / 终裁 F4】过渡期联机一律「不计分练习」：
	# 禁止客户端以本地胜负调 update-stats 写 ELO/战绩/奖励——
	# 双方各跑本地引擎、各判胜负，谁上报谁说了算就是刷分通道。
	# 服务端权威 game_end + match_id 校验落地后恢复排位（服务端改造项）。
	pass


# ── 换牌 / 发现 / 结算 ─────────────────────────────────────

func _show_mulligan() -> void:
	if _online:
		return   # 联机已自动 keep 双方起手并开打，见 _ready
	if bool(Router.payload.get("no_mulligan", false)):
		# 验收/截图用：跳过换牌直接开打（?screen=battle 走这条路）
		engine.mulligan_replace(_my_pid, [])
		engine.mulligan_replace(_opp_pid, [])
		engine.start_battle()
		_after_action()
		return
	var overlay := Overlay.new()
	add_child(overlay)
	overlay.add_title(Locale.t("game.mulligan", {}, "Choose cards to replace"))

	var row := UI.hbox(12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var picked: Array[String] = []
	var me := engine.state.player(_my_pid)
	var pw := clampf((get_viewport_rect().size.x - 120.0) / float(maxi(me.hand.size(), 1)) - 14.0,
			124.0, 176.0)
	var psize := Vector2(pw, round(pw * 1.613))
	for c in me.hand:
		var view := CardView.new()
		view.setup(c, "preview")
		view.resize_to(psize)
		view.clicked.connect(func(uid: String) -> void:
			if picked.has(uid):
				picked.erase(uid)
			else:
				picked.append(uid)
			view.selected = picked.has(uid)
			view.refresh())
		row.add_child(view)
	# 放得下就居中直排；放不下才套横向滚动（窄屏 6 张手牌时不能再把牌压小）
	var total_w: float = me.hand.size() * psize.x + maxf(me.hand.size() - 1, 0) * 12.0
	var avail_w: float = get_viewport_rect().size.x - 40.0
	if total_w > avail_w:
		var scroller := ScrollContainer.new()
		scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		scroller.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroller.custom_minimum_size = Vector2(avail_w, psize.y + 10)
		scroller.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		scroller.add_child(row)
		overlay.body.add_child(scroller)
	else:
		overlay.body.add_child(row)

	var confirm := UI.primary_button(Locale.t("common.confirm", {}, "Confirm"))
	confirm.custom_minimum_size = Vector2(220, 46)
	confirm.pressed.connect(func() -> void:
		engine.mulligan_replace(_my_pid, picked)
		engine.mulligan_replace(_opp_pid, [])
		engine.start_battle()
		overlay.queue_free()
		_after_action())
	var wrap := UI.hbox(0)
	wrap.alignment = BoxContainer.ALIGNMENT_CENTER
	wrap.add_child(confirm)
	overlay.body.add_child(wrap)


func _show_discover() -> void:
	if not engine.state.has_discover():
		return
	if _online:
		# 联机不让任意一端手选：两端都用同一套确定性 RNG 自动结算，
		# 否则「我选 A 你选 B」会立刻把两个客户端的状态撕开。
		engine.auto_resolve_discover()
		return
	if engine.state.discover_player_id != _my_pid:
		engine.auto_resolve_discover()
		_after_action()
		return

	var overlay := Overlay.new()
	add_child(overlay)
	overlay.add_title(Locale.t("game.discover", {}, "Choose a card"))
	var row := UI.hbox(14)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	for c in engine.state.discover_options:
		var view := CardView.new()
		view.setup(c, "preview")
		var picked: String = c.base_id
		view.clicked.connect(func(_uid: String) -> void:
			engine.pick_discover(picked)
			overlay.queue_free()
			_after_action())
		row.add_child(view)
	overlay.body.add_child(row)


func _elapsed_seconds() -> int:
	return maxi(0, int((Time.get_ticks_msec() - _started_msec) / 1000))


var _gold_at_start: int = 0
var _power_line_played := false

func _show_result() -> void:
	_result_shown = true
	var won := engine.state.winner_id == _my_pid
	var draw := engine.state.is_draw
	Audio.play_sfx("win" if won else "lose")
	var ctx := _analytics_ctx()
	ctx["result"] = "draw" if draw else ("win" if won else "lose")
	ctx["duration_ms"] = Time.get_ticks_msec() - _started_msec
	Analytics.track("battle_end", ctx)
	SaveData.record_result(won, draw)
	if _online:
		_report_online_result(won, draw)
	if Api.has_account():
		# F2：结算后立即尝试重放待入账奖励（联网时服务端账本入账，
		# 离线时留在队列，回来后由 online_changed / 下次结算触发）。
		Meta.flush_pending()

	# 元系统结算：冒险关走通关奖励，普通对局走胜场奖励 + ELO + 战令 XP
	var reward_lines: Array[String] = []
	var unlocked: Array = []
	var me := engine.state.player(_my_pid)
	var my_hero_id := str(me.hero.id) if me != null and me.hero != null else ""
	if _training_id != "":
		# 训练关：只记训练进度（不动 ELO / 天梯战绩），通关给勋章
		var tm := TrainingData.mission(_training_id)
		var score := mini(100, 40 + int(round(float(_damage_dealt) * 0.5)) + (30 if won else 0))
		var prog := Meta.record_training(_training_id, won, score)
		if won:
			reward_lines.append(Locale.t("training.completed", {}, "Completed"))
			reward_lines.append("★ " + TrainingData.reward_text(_training_id, 0))
		else:
			reward_lines.append(Locale.t("training.not_cleared", {}, "Not cleared yet"))
		if not tm.is_empty():
			reward_lines.append("%s %d" % [Locale.t("training.best_score", {}, "Best"),
					int(prog.get("best", score))])
	elif _mission_id != "":
		var m := MetaDefs.mission(_mission_id)
		var first_clear := not Meta.cleared_missions.has(_mission_id)
		if won:
			var res := Meta.clear_mission(_mission_id)
			unlocked = Meta.record_match({
				"won": true,
				"hero_id": my_hero_id,
				"damage": _damage_dealt,
				"boss": bool(m[6]) if m.size() > 6 else false,
				"duration": _elapsed_seconds(),
			})
			reward_lines.append("+%d %s" % [int(res.get("gold", 0)),
					Locale.t("common.gold", {}, "Gold")])
			for cid in res.get("cards", []):
				reward_lines.append("+ " + Locale.t("card.%s.name" % str(cid), {}, str(cid)))
			if not first_clear:
				reward_lines.append(Locale.t("adventure.cleared", {}, "Cleared"))
	else:
		if _online:
			# 【RK-03 / F4】联机过渡期不计分：不记战绩、不发 ELO/成就/奖励。
			reward_lines.append(Locale.t("game.practice_noscore", {},
					"Practice match — ranked rewards disabled"))
		else:
			unlocked = Meta.record_match({
				"won": won,
				"hero_id": my_hero_id,
				"damage": _damage_dealt,
				"duration": _elapsed_seconds(),
			})
			_last_reward_gold = Meta.last_match_pending_gold
			_last_reward_rarity = Enums.COMMON
			if won:
				# 之前这里只写「奖励」两个字，玩家看不到到底拿了多少
				# （实测赢了 +121 金币，面板上没有任何数字）。改成给具体数额。
				# F1/F2 后奖励走待入账：金币入账以服务端为准，这里标明。
				if _last_reward_gold > 0:
					reward_lines.append("+%d %s" % [_last_reward_gold,
							Locale.t("common.gold", {}, "Gold")])
				reward_lines.append(Locale.t("game.reward_card_added", {},
						"1 card added to your collection"))
			elif not draw:
				# 【UX-9】失败保底：小额金币安慰（待入账）+ 下一步引导
				reward_lines.append(Locale.t("game.consolation",
						{"gold": str(Meta.CONSOLATION_GOLD)},
						"Consolation +{gold} gold (pending sync)"))
				reward_lines.append(Locale.t("game.next_step_hint", {},
						"Tip: try the Adventure or upgrade your deck"))
		if not draw and not _online:
			reward_lines.append("%s %+d" % [Locale.t("leaderboard.rank", {}, "ELO"),
					int(Meta.history[0].get("change", 0)) if not Meta.history.is_empty() else 0])
		if Meta.pending_count() > 0:
			reward_lines.append(Locale.t("game.pending_settle", {"count": str(Meta.pending_count())},
					"%d reward(s) waiting to sync" % Meta.pending_count()))

	for a in unlocked:
		reward_lines.append("%s %s" % [Locale.t("achievement.unlocked", {}, "Achievement unlocked!"),
				Locale.t("achievement.%s.name" % str(a.get("id", "")), {}, str(a.get("id", "")))])
	# 打完一局就一笔勾销（源 AbandonPenalty.clearOnFinish）
	Meta.clear_abandon()
	# 【RK-01/F2】不再向服务端上报本地余额（sync_balance 已禁用）。
	# 本局奖励已进待入账队列，由 flush_pending 走服务端奖励接口入账。
	if Api.has_account():
		# 把这一局写进服务端 matches 表。以前只报金币和（联机时的）ELO，
		# 服务端一条对局记录都没有：客服收到「我明明赢了」查不到任何依据，
		# 换设备后对局历史也全丢。
		var mode := "online" if _online else ("training" if _training_id != "" \
				else ("boss" if (not _mission_id.is_empty() and MetaDefs.mission(_mission_id).size() > 6 \
				and bool(MetaDefs.mission(_mission_id)[6])) else ("mission" if not _mission_id.is_empty() else "ai")))
		Api.record_match({
			"won": won, "draw": draw, "heroId": my_hero_id,
			"damage": _damage_dealt, "duration": _elapsed_seconds(),
			"mode": mode,
			# SEC-10：服务端按 match_id 幂等收终局；离线局为空串。
			"matchId": _match_id,
			"rewardGold": _last_reward_gold,
		})

	if _run_mode:
		var remaining := 0
		if me != null:
			remaining = maxi(0, me.health)
		var earned := 0
		if won and _mission_id != "":
			var mm := MetaDefs.mission(_mission_id)
			if mm.size() > 4:
				earned = int(mm[4])
		Meta.pending_run_result = {
			"victory": won,
			"hp": remaining,
			"gold": earned,
			"mission": _mission_id,
		}

	var overlay := Overlay.new()
	add_child(overlay)
	var title_text := Locale.t("game.draw", {}, "Draw")
	var color := UI.TEXT
	if not draw:
		title_text = Locale.t("game.victory" if won else "game.defeat", {},
				"Victory" if won else "Defeat")
		color = UI.GOLD if won else UI.BLOOD
	overlay.add_title(title_text, UI.FS_H1, color)
	overlay.body.add_child(UI.label(
			Locale.t("game.victory_desc" if won else "game.defeat_desc", {},
					"Congratulations!" if won else "Better luck next time!"),
			UI.FS_BODY, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
	# 新卡前景展示：本局真正发到收藏的那张卡，做成结算的视觉焦点
	# （之前卡沉在背景暗化层里，玩家根本不知道拿到了什么）。
	var show_card := str(Meta.last_match_reward_card)
	var card_added_text := Locale.t("game.reward_card_added", {}, "1 card added to your collection")
	if show_card != "" and Database.template(show_card) != null:
		var show_center := CenterContainer.new()
		var show_view := CardView.new()
		show_view.setup(Database.template(show_card), "small", false)
		show_view.resize_to(Vector2(140, 200))
		show_center.add_child(show_view)
		overlay.body.add_child(show_center)
		overlay.body.add_child(UI.label(Locale.t("card.%s.name" % show_card, {}, show_card),
				UI.FS_BODY, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	# 奖励行分主次：到账数额（"+N …"）用正文字号金色强调，
	# 排名/成就等次要信息退到暗色小字。
	for line in reward_lines:
		if show_card != "" and line == card_added_text:
			continue   # 卡已在前景展示，不再重复一行小字
		var primary := line.begins_with("+")
		overlay.body.add_child(UI.label(line,
				UI.FS_BODY if primary else UI.FS_SMALL,
				UI.GOLD if primary else UI.TEXT_DIM,
				HORIZONTAL_ALIGNMENT_CENTER))
	# 金币入袋的声音：之前结算只有 win/lose 一个音，拿没拿到钱听不出来。
	# 只有真的增加了金币才播，避免失败局也响。
	if Meta.gold > _gold_at_start:
		Audio.play_sfx("gold", 0.05)

	var row := UI.hbox(14)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var rematch := UI.primary_button(Locale.t("game.btn_rematch", {}, "Rematch"))
	rematch.custom_minimum_size = Vector2(180, 46)
	rematch.pressed.connect(func() -> void:
		if _training_id != "":
			Router.go("training")
		elif _mission_id == "":
			Router.go("battle", Router.payload)
		else:
			Router.go("adventure"))
	row.add_child(rematch)
	var back := UI.button(Locale.t("game.btn_return", {}, "Return to Menu"))
	back.custom_minimum_size = Vector2(180, 46)
	back.pressed.connect(func() -> void: Router.go("adventure" if _run_mode else "menu"))
	row.add_child(back)
	overlay.body.add_child(row)

	# 源端结算页的「看广告双倍奖励」：只有普通对局、且赢了才出现
	if won and _mission_id == "" and _training_id == "":
		var double_btn := UI.button(Locale.t("game.ad_double_reward", {}, "Double rewards (ad)"),
				UI.FS_SMALL)
		double_btn.custom_minimum_size = Vector2(240, 38)
		double_btn.pressed.connect(func() -> void: await _claim_double_reward(overlay, double_btn))
		var wrap2 := UI.hbox(8)
		wrap2.alignment = BoxContainer.ALIGNMENT_CENTER
		var x2 := UI.label("×2", UI.FS_BODY, UI.GOLD)
		wrap2.add_child(x2)
		wrap2.add_child(double_btn)
		overlay.body.add_child(wrap2)


## 源端 `_claimDoubleReward`：先播完激励视频才发；发的是
## 「再给一份金币 + 同稀有度随机一张随从卡」，不是把分数翻倍。
## 【C-07/PR-02 修复】失败不再永久锁死：只在广告播放期间置灰，
## 失败恢复可点、文案回到「重试」；成功才写「已翻倍」。
## 【RK-01/F2】金币与卡牌不再本地发放，进待入账队列由服务端账本入账。
func _claim_double_reward(_overlay: Overlay, btn: Button) -> void:
	btn.disabled = true
	if not await AdService.show_rewarded(AdService.PLACEMENT_GOLD_BONUS):
		_battle_toast(Locale.t("game.ad_failed", {}, "Ad not completed"))
		btn.disabled = false
		btn.text = Locale.t("game.ad_retry", {}, "Retry")
		return
	btn.text = Locale.t("game.reward_doubled", {}, "Rewards doubled")
	var extra_gold := _last_reward_gold
	if extra_gold > 0:
		# 服务端成功才直接对齐；失败/离线一律排队，不本地造钱（RK-07）。
		var ad := await Api.add_gold(extra_gold, "reward:ad_gold_%d"
				% int(Time.get_unix_time_from_system() * 1000.0))
		if bool(ad.get("success", false)) and ad.has("gold"):
			Meta.gold = int(ad.get("gold", Meta.gold))
			Meta.currency_changed.emit(Meta.gold, Meta.gems, Meta.dust)
			Meta.save_game()
		else:
			Meta.queue_pending("gold", {"amount": extra_gold,
					"id": "ad_gold_%d" % int(Time.get_unix_time_from_system() * 1000.0)})
	var pool: Array = []
	for c in Database.all_cards():
		if c.is_minion() and c.rarity == _last_reward_rarity:
			pool.append(c)
	if not pool.is_empty():
		var pick: CardData = pool[int(Time.get_unix_time_from_system()) % pool.size()]
		Meta.queue_pending("card", {"item": pick.base_id,
				"id": "ad_card_%d" % int(Time.get_unix_time_from_system() * 1000.0)})
	_battle_toast(Locale.t("game.reward_doubled", {}, "Rewards doubled") +
			(" +%d %s" % [extra_gold, Locale.t("common.gold", {}, "Gold")]))


## 对战页是 extends Control，没有 ScreenBase 的 toast；这里给一条居中短提示
func _battle_toast(text: String) -> void:
	var l := UI.label(text, UI.FS_BODY, UI.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	l.custom_minimum_size = Vector2(get_viewport_rect().size.x, 0)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.position = Vector2(0, get_viewport_rect().size.y * 0.18)
	add_child(l)
	var tween := create_tween()
	tween.tween_interval(UI.motion_duration(1.2))
	tween.tween_property(l, "modulate:a", 0.0, UI.motion_duration(0.6))
	tween.tween_callback(func() -> void: l.queue_free())


## 模态遮罩：暗底 + 居中竖排内容
class Overlay extends Control:

	var body: VBoxContainer

	func _init() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_STOP
		var dim := ColorRect.new()
		dim.color = Color(0.02, 0.03, 0.05, 0.93)
		dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(dim)
		var center := CenterContainer.new()
		center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(center)
		body = VBoxContainer.new()
		body.alignment = BoxContainer.ALIGNMENT_CENTER
		body.add_theme_constant_override("separation", 14)
		center.add_child(body)

	func add_title(text: String, size: int = UI.FS_H2, color: Color = UI.GOLD) -> void:
		var l := UI.title(text, size, color)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		body.add_child(l)


## 仅供 tests/layout_probe.gd：跳过换牌直接开打，并给双方各上几张随从，
## 这样探针量到的是真实对局中的战场高度，而不是空场。
func _probe_prepare() -> void:
	for child in get_children():
		if child is Overlay:
			child.queue_free()
	var me := engine.state.player(_my_pid)
	var opp := engine.state.player(_opp_pid)
	if engine.state.turn_number == 0:
		engine.mulligan_replace(_my_pid, [])
		engine.mulligan_replace(_opp_pid, [])
		engine.start_battle()
	for i in 3:
		if not me.hand.is_empty():
			engine.play_card(_my_pid, me.hand[0].uid)
		if not opp.hand.is_empty():
			engine.play_card(_opp_pid, opp.hand[0].uid)
	_refresh_all()
