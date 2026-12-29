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
var _hand_row: Control
var _hand_scroll: Control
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
## 出牌前一瞬的手牌矩形（牌还停在被选中的抬起位置）。
## _clear_selection() 会把它按回基线、_refresh_all() 又会重建手牌节点，
## 所以起飞点只能在这之前抓，否则幽灵卡会「先从抬起位置掉回去、再飞出去」。
var _pre_play_rects: Dictionary = {}
## 正在飞行的我方随从 uid：飞行途中战场里对应的视图先藏起来，
## 落定那一刻才长出来（否则同一张牌会同时出现在空中和场上）
var _incoming_armed := false
var _incoming_until: int = 0
var _incoming_view: CardView = null
## 出牌前我方战场的 uid 集合：出牌后 uid 会重新生成（B001_5 -> B001_61），
## 所以「哪张是这次新上场的」只能靠集合差，不能比 uid。
var _pre_board_uids: Dictionary = {}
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
var _confirm_overlay: Control = null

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
## 倒计时音效的上一次整数秒，避免每帧重复播放
var _countdown_tick_sec := -1
var _fatigue_warned := false
var _turn_timer: Control = null
## _layout_rows 实际分给每片战场的可用高度（随从牌尺寸与之联动）
var _zone_h: float = 0.0
## 行高重排防抖：最小尺寸变化可能连续触发，合并到下一帧只算一次
var _layout_queued: bool = false
## 正在应用自己算出的行高：此时的 minimum_size_changed 是自身造成的，不再重入
var _in_layout: bool = false
var _turn_owner: String = ""
var _prep_layer: Control = null
# 伤害/增益飘字与死亡淡出（源 _diffPlayer / _showDamage / _showStatBuff / _dyingCards）
var _fx_layer: Control
## 本次动作前的我方手牌矩形（uid → Rect2）：出牌飞卡动效的起点
var _hand_anchors: Dictionary = {}
## 当前在场的大字宣告节点：新的宣告出现时旧的一律清掉，多处同时宣告不会叠字
var _announce_nodes: Array = []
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
## 对手的展示名：联机用「对手」（或后台给的昵称），本地对局用每局随机匿名昵称；
## 对战与结算界面都不再出现「AI」字样。
var _opp_nick: String = ""
var _seq: int = 0
var _seen_seq: int = 0
var _remote_seed: int = 0
var _poll_timer: Timer = null
var _poll_busy: bool = false
var _sync_label: Label = null

# ── WebSocket 实时通道与服务端权威回合时钟 ──
var _server_deadline_ms: float = 0.0
var _server_budget_ms: float = 20000.0
var _server_active_odid: String = ""
var _server_turn_index: int = 0
## 引擎还没建好（等 seed / 初始化阶段）提前通过 WS 到达的动作先缓冲，建局后按序回放
var _early_actions: Array = []
var _pulse_tween: Tween = null


func _ready() -> void:
	Audio.play_music("battle")
	_started_msec = Time.get_ticks_msec()
	_gold_at_start = Meta.gold
	UI.apply_base_size(get_window(), portrait_base())
	theme = UI.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(Backdrop.new())
	_read_payload()
	if _online:
		_bind_realtime()
	if _online and not _is_host:
		# 客机：先等主机的 seed，拿到之前不能建局（否则两边牌序不一致）
		await _wait_for_seed()
	_setup_engine()
	_build_ui()
	_layout_rows()
	_make_fx_layer()
	_snapshot = _snapshot_state()
	resized.connect(_layout_rows)
	get_window().size_changed.connect(func() -> void:
		UI.apply_base_size(get_window(), portrait_base())
		_layout_rows())
	_refresh_all()
	# 对战页不是 ScreenBase 的子类，按钮反馈要自己补：结束回合 / 暂停 / 技能
	# 这些既有 UI.button() 的，也有直接 Button.new() 的，统一走一次 polish，
	# 保证按下去会缩、松手会弹、并带点击音与涟漪。
	UI.polish_tree(self)
	# 首帧的固定行高度还没算完，刷新完再收敛一次，否则底部操作条会被顶出屏幕
	call_deferred("_layout_rows")
	if _online:
		Rt.join_room(_match_id)
		_start_poll()
		if _is_host:
			_send("start", {"seed": engine.state.seed_value, "hero": str(Router.payload.get("hero", ""))})
			# 联机不做换牌：双方直接开打，省掉一轮需要对齐的交互
			engine.mulligan_replace(_my_pid, [])
			engine.mulligan_replace(_opp_pid, [])
			engine.start_battle()
			_send("begin", {})
			_after_action()
		_flush_early_actions()
	_show_mulligan()
	Analytics.track("battle_begin", _analytics_ctx())


func _exit_tree() -> void:
	if Rt.action_received.is_connected(_on_rt_action):
		Rt.action_received.disconnect(_on_rt_action)
	if Rt.turn_changed.is_connected(_on_rt_turn):
		Rt.turn_changed.disconnect(_on_rt_turn)
	if _match_id != "":
		Rt.leave_room(_match_id)
	if is_instance_valid(_pulse_tween):
		_pulse_tween.kill()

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


## 随机匿名昵称池：本地对局的「对手」是一个有名有姓的人，而不是明写的 AI。
const OPP_NICK_POOL := [
	"青衫听雨", "竹林弈客", "松间月", "半盏清茶", "水墨晴川", "落梅风", "长亭晚风",
	"孤舟蓑笠", "寒江独钓", "燕赵行者", "星河入梦", "南风知意", "白衣渡江", "清酒慰风尘",
	"踏雪寻梅", "长安夜雨", "琴心剑胆", "山高水长", "纸上谈兵", "晚来风急", "墨染青衣",
	"一苇渡江", "空山新雨", "听雪吹笛", "云深客", "醉卧沙场", "姑苏城外", "北望长安",
	"静水流深", "月下独酌",
]

func _roll_opp_nick() -> String:
	return str(OPP_NICK_POOL[randi() % OPP_NICK_POOL.size()])


## 倒计时：联机时由「服务端 turn.deadline - 对齐后的服务器当前时间」驱动，
## 双方回合都显示同一个倒计时（己方/对方剩余时间完全一致），超时交回合由服务端裁决广播。
func _process(delta: float) -> void:
	delta = minf(delta, 0.1)
	if _ai_paused:
		return
	_update_aim()
	if engine == null or _result_shown or engine.state.is_ended() or engine.state.phase != Enums.PHASE_PLAYING:
		_reset_countdown_visuals(true)
		return
	if _online and _server_deadline_ms > 0.0 and Rt.is_open():
		var left := maxf(0.0, (_server_deadline_ms - Rt.server_now_ms()) / 1000.0)
		_render_countdown(left, _server_budget_ms / 1000.0)
		# 归 0 后不本地擅自 end_turn，等服务端 ~200ms 内下发的权威超时动作，两端同时交回合
		return

	# 单机模式 / WS 断线兜底：本地回合计时（只在自己回合计时）
	if not engine.is_my_turn(_my_pid) or _ai_busy:
		_reset_countdown_visuals(true)
		return
	var owner := str(engine.state.turn_number)
	if owner != _turn_owner:
		_turn_owner = owner
		_turn_left = float(_turn_budget())
		_countdown_pulsing = false
		if is_instance_valid(_turn_timer):
			_turn_timer.call("set_state", float(_turn_budget()), float(_turn_budget()), true)
	_turn_left = maxf(_turn_left - delta, 0.0)
	_render_countdown(_turn_left, float(_turn_budget()))
	if _turn_left <= 0.0:
		_turn_owner = ""
		_on_end_turn()


func _render_countdown(left: float, budget_sec: float) -> void:
	# 2026-12-27 第五轮：颜色、脉冲、流动全部下沉到 battle_turn_timer.gd，
	# 这里只喂「剩余秒数 / 总秒数 / 是否轮到我方」，避免两处各画一半。
	if is_instance_valid(_turn_timer):
		_turn_timer.call("set_state", left, budget_sec, true)
	# 最后 5 秒每秒一记轻叩，归零一记低钟：让「时间不够」先听见、再看见
	var sec := int(ceil(maxf(left, 0.0)))
	if sec != _countdown_tick_sec:
		_countdown_tick_sec = sec
		if sec >= 1 and sec <= 5:
			Audio.play_sfx("tick")
		elif sec == 0:
			Audio.play_sfx("warning")
	if left > 5.0 and _countdown_pulsing:
		_countdown_pulsing = false
		if is_instance_valid(_pulse_tween):
			_pulse_tween.kill()
			_pulse_tween = null


func _reset_countdown_visuals(clear_text: bool) -> void:
	if clear_text and is_instance_valid(_turn_timer):
		_turn_timer.call("clear")
	_countdown_pulsing = false
	_countdown_tick_sec = -1
	if is_instance_valid(_pulse_tween):
		_pulse_tween.kill()
		_pulse_tween = null


func _read_payload() -> void:
	var payload := Router.payload
	# 对局前在选英雄页挑的卡组 id（空则用启用卡组）
	_payload_deck = str(payload.get("deck", ""))
	_online = bool(payload.get("online", false))
	_pk_flow = bool(payload.get("pk_flow", _online))
	_opp_nick = Locale.t("game.opponent_word", {}, "对手")
	if not _online:
		# 本地对局（匹配降级 / 休闲 / 冒险 / 训练）：每局随机一个匿名昵称，不显示「AI」
		_opp_nick = _roll_opp_nick()
		return
	_is_host = bool(payload.get("is_host", true))
	_match_id = str(payload.get("match_id", ""))
	_opp_id = str(payload.get("opp_id", ""))
	var given_name := str(payload.get("opp_name", ""))
	if given_name != "":
		_opp_nick = given_name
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
	var apply_margin := func() -> void:
		var ins: Dictionary = Layout.insets()
		margin.add_theme_constant_override("margin_left", 14 + int(round(float(ins.get("left", 0.0)))))
		margin.add_theme_constant_override("margin_right", 14 + int(round(float(ins.get("right", 0.0)))))
		margin.add_theme_constant_override("margin_top", 8 + int(round(float(ins.get("top", 0.0)))))
		margin.add_theme_constant_override("margin_bottom", 8 + int(round(float(ins.get("bottom", 0.0)))))
	apply_margin.call()
	Layout.insets_changed.connect(apply_margin)
	add_child(margin)

	var root := VBoxContainer.new()
	# 2026-12-27 范式重构：对照炉石 / Marvel Snap 的真实战斗界面，旧结构的问题不在
	# 「某一行太高」，而在**每一行都是一条独立的深底横带**——六条横带自上而下堆叠，
	# 画面被切成一格一格，中间两片战场反而成了最窄的一格，剩下的都是空底板。
	# 成熟卡牌只保留三块视觉重量：
	#   ① 英雄信息：贴在对手/自己一侧，浮在背景上、没有独立底框；
	#   ② 两片战场：吃掉中间全部剩余高度；
	#   ③ 操作 HUD：贴着回合计时，一行放下「回合数 / 倒计时 / 引信 / 结束回合 / 暂停」。
	# 战斗日志与退出从 HUD 里拿出去，放右上角独立入口——职责不同，就不该共用一条带。
	root.add_theme_constant_override("separation", 8)
	# 余量由两片战场 EXPAND 吸收，root 不再做垂直居中（否则余量变成上下留白）
	root.alignment = BoxContainer.ALIGNMENT_BEGIN
	# 任何一行（手牌/底栏/英雄条）的最小尺寸变化都重新分配战场高度，
	# 避免「布局时字号还没量稳 -> 稍后长高几像素 -> 底栏被挤出视口」
	root.minimum_size_changed.connect(_schedule_layout_rows)
	margin.add_child(root)

	# ① 顶部：对手英雄信息（靠左、无底框）｜战斗日志 / 退出（靠右、独立入口）
	_opp_panel = UI.vbox(0)
	root.add_child(_top_row())

	# ② 敌方战场：吃满中间高度
	_opp_zone = _make_zone()
	_opp_board = _opp_zone.get_child(0)
	root.add_child(_opp_zone)

	# ③ 中线 HUD：我方英雄信息 / 回合数 / 你的回合 / 倒计时 / 引信 / 武器 / 技能 / 结束回合 / 暂停，同一行
	_my_panel = UI.vbox(0)
	root.add_child(_midline())

	# ④ 我方战场
	_my_zone = _make_zone()
	_my_board = _my_zone.get_child(0)
	root.add_child(_my_zone)

	# ⑤ 底部：只有手牌，占满整宽并居中
	root.add_child(_bottom_row())

	_build_log_overlay()
	_build_pause_overlay()


## 顶部条：对手英雄信息靠左 + 右上角独立的「战斗日志 / 退出」。
## 这两类东西职责完全不同：前者是本局状态，后者是随时能按的系统入口。
## 以前把它们塞进同一条横带，才逼得整页必须「一行一个框」。
func _top_row() -> Control:
	var row := UI.hbox(10)
	row.custom_minimum_size = Vector2(0, 56)
	var hb := _hero_block(_opp_panel, false)
	hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(hb)

	var log_btn := UI.ghost_button(Locale.t("game.battle_log", {}, "Battle log"), UI.FS_SMALL)
	log_btn.custom_minimum_size = Vector2(78, 44)
	_compact_hud_button(log_btn, 44, 4.0)
	log_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	log_btn.pressed.connect(_toggle_log)
	row.add_child(log_btn)

	var quit := UI.pill_button(Locale.t("game.exit", {}, "Quit"), UI.FS_SMALL)
	quit.custom_minimum_size = Vector2(58, 44)
	_compact_hud_button(quit, 44, 4.0)
	quit.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	quit.pressed.connect(_confirm_exit)
	row.add_child(quit)
	return row


## 底部：只有手牌，占满整宽、以屏幕中心居中。
## 用户的关键意见：英雄说明不要横贯整条，把它挪到英雄头像右面（并入 HUD），
## 让出的中间空间全部给手牌——手牌才能整张放大，并且整体下移贴近拇指。
func _bottom_row() -> Control:
	# 2026-12-27 用户意见：我方英雄头像/介绍/能量条挪到**左下角**，和手牌同一条；
	# 中间只留回合计时与按钮，手牌区因此可以整体上移贴近战场（去掉中间的大空隙）。
	var row := UI.hbox(10)
	# 不写死最小高：整行高度由「手牌区（牌高 + 呼吸）」与英雄块取大者决定，
	# 否则这里多算的 200 会让 _layout_rows 把余量留给手牌带，牌上方出现一条空隙。
	row.custom_minimum_size = Vector2(0, 0)
	var hb := _hero_block(_my_panel, true)
	hb.custom_minimum_size = Vector2(HERO_BLOCK_W, 80)
	hb.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	hb.size_flags_vertical = Control.SIZE_SHRINK_END
	row.add_child(hb)

	var hand_box := Control.new()
	_hand_scroll = hand_box
	hand_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hand_box.clip_contents = false
	hand_box.custom_minimum_size = Vector2(0, 210)
	# 手牌区不再用 ScrollContainer（纵向滚动会把手牌高度压扁、卡图缩成一条），
	# 改成普通容器 + HandFan 自己排布：牌尺寸不缩，放不下才重叠。
	var fan := preload("res://scripts/ui/battle_hand_fan.gd").new()
	_hand_row = fan
	fan.name = "HandFan"
	fan.set("center_bias", (HERO_BLOCK_W + 10.0) * 0.5)
	fan.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fan.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hand_box.add_child(fan)
	fan.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.add_child(hand_box)
	return row


## 英雄区：头像 + 名字/学派 + 法力 + 血甲 + 牌库/手牌 + 技能。
## 双方同一套结构，只是对手的手牌用「牌背 + 数字」，避免一边有图一边只有字。
## 战斗中直接浮在背景上的文字统一加描边。
## 去掉所有底板/胶囊底色后（用户连续三轮反对「黑框」），可读性只能靠 outline：
## 深色描边 + 亮色字，压在黄昏雾、旗帜、山影上都读得清，也不需要任何矩形背景。
func _ink(l: Label, px: int = 5) -> Label:
	if l == null:
		return l
	l.add_theme_constant_override("outline_size", px)
	l.add_theme_color_override("font_outline_color", Color(0.03, 0.05, 0.07, 0.9))
	return l


func _hero_block(box: VBoxContainer, mine: bool) -> Control:
	var panel := UI.panel(UI.SIDE, 10, UI.BORDER_SOFT)
	# 2026-12-27 第四轮：用户明确「怎么这么喜欢用背景黑框」。英雄信息也彻底不留底板：
	# 头像、名字、血量徽、能量豆本身就是有体积的图形，直接浮在战场上即可（炉石同款做法）；
	# 文字全部走 outline 描边，靠雾也读得清。
	var empty_sb := StyleBoxEmpty.new()
	empty_sb.content_margin_left = 8
	empty_sb.content_margin_right = 8
	empty_sb.content_margin_top = 4
	empty_sb.content_margin_bottom = 4
	panel.add_theme_stylebox_override("panel", empty_sb)
	panel.custom_minimum_size = Vector2(0, 48)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_FILL
	# 用自定义外层容器固定 48px 高度，内嵌 box 不参与父 VBox 的最小高度计算
	var shell := Control.new()
	shell.set_script(preload("res://scripts/ui/battle_hero_panel.gd"))
	# 高度由 battle_hero_panel.gd 按屏高锁定（紧凑 48 / 宽松 92）；这里的初值保持一致，
	# 避免脚本 _ready 覆盖前的首帧用旧值把布局顶高。
	shell.custom_minimum_size = Vector2(0, 56 if get_viewport_rect().size.y <= 760.0 else 92)
	# 我方英雄移到左下角后走两行（上行身份、下行能量豆/牌手），需要比单行 HUD 更高
	if mine:
		shell.set("force_h", 80.0)
		shell.custom_minimum_size = Vector2(HERO_BLOCK_W, 80)
	shell.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.add_child(box)
	panel.resized.connect(func() -> void:
		box.size = Vector2(box.size.x, minf(box.size.y, panel.size.y)))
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
	return shell


func _midline() -> Control:
	# 2026-12-27 第三轮：用户指出「左右都空、倒计时太小」，并且重申「元素独立」。
	# 现在这行按职责分三段，各自贴边、互不套框：
	#   左：第 N 回合 / 你的回合（贴左）｜中：大号倒计时 + 长引信（吃满中间）
	#   右：英雄技能 / 结束回合 / 暂停（贴右）
	var row := UI.hbox(12)
	row.custom_minimum_size = Vector2(0, 60)

	# 左：回合信息胶囊，贴左端，把原来左半屏的空白用掉
	var turn_cap := PanelContainer.new()
	# 2026-12-27 第四轮：用户再次点名「第几回合／对方回合还有个黑框」。
	# 这里彻底不留任何底板：回合信息就是浮在战场上的字，靠描边保证可读。
	var tc := StyleBoxEmpty.new()
	tc.content_margin_left = 14
	tc.content_margin_right = 6
	tc.content_margin_top = 3
	tc.content_margin_bottom = 3
	turn_cap.add_theme_stylebox_override("panel", tc)
	turn_cap.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	turn_cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var trow := UI.hbox(10)
	turn_cap.add_child(trow)

	_turn_counter = UI.label("", UI.FS_H3, UI.TEXT)
	_turn_counter.custom_minimum_size = Vector2(84, 0)
	_ink(_turn_counter, 4)
	trow.add_child(_turn_counter)

	var narrow_mid := get_viewport_rect().size.x < 760.0
	_turn_label = UI.label("", UI.FS_SMALL, UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT)
	_turn_label.custom_minimum_size = Vector2(64 if narrow_mid else 84, 0)
	_turn_label.clip_text = true
	_turn_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_ink(_turn_label, 4)
	trow.add_child(_turn_label)

	_hint = UI.label("", UI.FS_TINY, UI.TEXT_DIM)
	_hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_ink(_hint, 4)
	trow.add_child(_hint)
	row.add_child(turn_cap)

	# 中：倒计时数字放大到 28 号，引信条拉长吃满中间剩余宽度
	# 2026-12-27 第五轮：用户嫌横贯整屏的金进度条「太丑」，改为自绘特效计时器——
	# 环形沙漏（剩余时间沿环消耗、末端呼吸光点）+ 环内大秒数 + 右侧流动细引线。
	_turn_timer = preload("res://scripts/ui/battle_turn_timer.gd").new()
	_turn_timer.set("motion_ok", bool(SaveData.get_setting("motion", true)))
	_turn_timer.custom_minimum_size = Vector2(0, 60)
	_turn_timer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_turn_timer.size_flags_vertical = Control.SIZE_FILL
	row.add_child(_turn_timer)

	_ai_phase_label = UI.label("", UI.FS_TINY, UI.CRIMSON)
	_ai_phase_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_ai_phase_label.visible = false
	row.add_child(_ai_phase_label)

	# 右：本回合能干什么 + 结束回合 / 暂停
	var acts := _side_actions()
	acts.size_flags_horizontal = Control.SIZE_SHRINK_END
	acts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(acts)

	_end_btn = UI.primary_button(Locale.t("game.end_turn", {}, "End Turn"))
	_end_btn.custom_minimum_size = Vector2(146, 52)
	_compact_hud_button(_end_btn, 52, 6.0)
	_end_btn.focus_mode = Control.FOCUS_NONE
	_end_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_end_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_end_btn.pressed.connect(_on_end_turn)
	row.add_child(_end_btn)

	_pause_btn = UI.icon_button("pause", 22,
			Locale.t("game.pause_btn", {}, "Pause"), 52, UI.GOLD_DIM, true)
	_pause_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_pause_btn.focus_mode = Control.FOCUS_NONE
	_pause_btn.pressed.connect(_toggle_pause)
	row.add_child(_pause_btn)
	return row


## HUD 弹性空白：把左胶囊/中胶囊/右按钮组拉开，互不挤压。
func _hud_spacer() -> Control:
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return sp


## 战斗 HUD 密集按钮紧凑化。
## 全局按钮样式为了主菜单等稀疏场景：TOUCH_MIN=61 + 四态 stylebox 各 12px 垂直
## 内边距，塞进 720p 战斗页后中线/底栏被撑到 67~77px，战场反而最小。战斗内是
## 高频密集操作，44~48 逻辑高（1080p 真机约 66~72 物理像素）已满足触控，因此
## 这里复制各按钮自己的 stylebox（不污染全局主题）压垂直 margin，并绕开
## touch_min_h() 的 61 下限。水平 margin、配色、阴影、按压反馈全部保留。
func _compact_hud_button(b: Button, h: float, margin_v: float = 6.0) -> void:
	b.custom_minimum_size.y = h
	for st in ["normal", "hover", "pressed", "disabled"]:
		var src := b.get_theme_stylebox(st)
		if src is StyleBoxFlat:
			var sb := (src as StyleBoxFlat).duplicate() as StyleBoxFlat
			sb.content_margin_top = margin_v
			sb.content_margin_bottom = margin_v
			b.add_theme_stylebox_override(st, sb)
	var fsrc := b.get_theme_stylebox("focus")
	if fsrc is StyleBoxFlat:
		var fsb := (fsrc as StyleBoxFlat).duplicate() as StyleBoxFlat
		fsb.content_margin_top = margin_v
		fsb.content_margin_bottom = margin_v
		b.add_theme_stylebox_override("focus", fsb)


## 英雄身边的专属操作：武器攻击 + 英雄技能。
## 2026-12-27：从原来的「底部整条操作栏」拆出来，收进我方英雄信息下面的小竖列里。
## 理由与用户意见一致——这类操作属于「我这个英雄能干什么」，就近放；
## 结束回合/暂停属于「本回合还要多久」，归到回合计时那条 HUD；两者不再挤在同一条。
func _side_actions() -> Control:
	var row := UI.hbox(8)
	row.custom_minimum_size = Vector2(0, 46)

	_weapon_btn = UI.button(Locale.t("game.weapon_attack", {}, "Weapon"), UI.FS_SMALL)
	_weapon_btn.custom_minimum_size = Vector2(126, 44)
	_compact_hud_button(_weapon_btn, 44, 5.0)
	_weapon_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_weapon_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_weapon_btn.pressed.connect(_on_weapon_attack)
	row.add_child(_weapon_btn)

	# 英雄技能：圆形钮（✦ 金字 + 左上蓝水晶费角标），说明放 tooltip
	_power_btn = Button.new()
	_power_btn.custom_minimum_size = Vector2(46, 46)
	# 肉在 HBox 里默认纵向 FILL，会被拉成 44×52 的椭圆；技能钮必须是正圆铜章
	_power_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# 横纵都不许被 HBox 分配压缩：正圆章一旦被挤成 33×43 的椭圆，就像一枚坏掉的棋子
	_power_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_power_btn.focus_mode = Control.FOCUS_NONE
	_power_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_power_btn.text = "✦"
	_power_btn.add_theme_font_size_override("font_size", UI.FS_H2)
	_power_btn.add_theme_color_override("font_color", UI.GOLD)
	_power_btn.add_theme_color_override("font_hover_color", Color(1.15, 1.08, 0.9))
	_power_btn.add_theme_color_override("font_pressed_color", Color(0.9, 0.85, 0.7))
	_power_btn.add_theme_color_override("font_disabled_color", Color(UI.GOLD_BRIGHT, 0.62))
	_power_btn.pressed.connect(_on_hero_power)
	UI.wire_click(_power_btn)
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0, 0, 0, 0)
	psb.border_color = Color(0, 0, 0, 0)
	psb.set_border_width_all(0)
	psb.set_corner_radius_all(23)
	psb.set_content_margin_all(0)
	_power_btn.add_theme_stylebox_override("normal", psb)
	var psb_h := psb.duplicate()
	psb_h.bg_color = Color(1, 0.9, 0.7, 0.10)
	_power_btn.add_theme_stylebox_override("hover", psb_h)
	var psb_p := psb.duplicate()
	psb_p.bg_color = Color(0, 0, 0, 0.22)
	_power_btn.add_theme_stylebox_override("pressed", psb_p)
	var psb_d := psb.duplicate()
	psb_d.bg_color = Color(0, 0, 0, 0)
	psb_d.border_color = Color(UI.GOLD, 0.45)
	_power_btn.add_theme_stylebox_override("disabled", psb_d)
	# 铜盘本体（自绘正圆）
	var pdisc := PowerDisc.new()
	# 子节点默认画在按钮文字之上，圆盘会把 ✦ 整个盖掉——必须压到父节点后面
	pdisc.show_behind_parent = true
	_power_btn.add_child(pdisc)
	# 费用水晶角标
	var pbadge := Panel.new()
	pbadge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pbadge.add_theme_stylebox_override("panel", UI.stylebox(Color("#3d85ba"), 10, Color("#b4d9f5"), 1, 0))
	pbadge.custom_minimum_size = Vector2(20, 20)
	pbadge.size = Vector2(20, 20)
	pbadge.position = Vector2(44 - 15, -5)
	var pbadge_l := UI.label(str(BattleRules.HERO_POWER_COST), 13, Color("#eaf3fb"), HORIZONTAL_ALIGNMENT_CENTER)
	pbadge_l.position = Vector2(0, 1)
	pbadge_l.size = Vector2(20, 18)
	pbadge.add_child(pbadge_l)
	_power_btn.add_child(pbadge)
	row.add_child(_power_btn)
	return row


## 暂停菜单：暗底 + 描金弹窗，「继续」与「退出对战」都要能点；
## 点暗底空白处也能继续。暂停期间回合计时冻结（见 _process）。
func _build_pause_overlay() -> void:
	_pause_overlay = ColorRect.new()
	(_pause_overlay as ColorRect).color = Color(0, 0, 0, 0.68)
	_pause_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_overlay.visible = false
	add_child(_pause_overlay)
	_pause_overlay.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			_set_paused(false))
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_overlay.add_child(center)
	var panel := UI.dialog_panel(minf(440.0, get_viewport_rect().size.x - 56.0))
	center.add_child(panel)
	var box := UI.vbox(10)
	panel.add_child(box)
	var t := UI.title(Locale.t("game.paused", {}, "Paused"), UI.FS_H2, UI.GOLD)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	box.add_child(UI.label(Locale.t("game.tap_to_continue", {}, "Tap to continue"),
			UI.FS_SMALL, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
	var resume := UI.primary_button(Locale.t("game.continue_btn", {}, "Continue"))
	resume.custom_minimum_size = Vector2(0, UI.touch_min_h(48))
	resume.pressed.connect(func() -> void: _set_paused(false))
	box.add_child(resume)
	var exit_b := UI.accent_button(Locale.t("game.exit_battle", {}, "退出对战"), "danger", UI.FS_BODY)
	exit_b.custom_minimum_size = Vector2(0, UI.touch_min_h(46))
	exit_b.pressed.connect(func() -> void: _confirm_exit())
	box.add_child(exit_b)


func _toggle_pause() -> void:
	_set_paused(not _ai_paused)


func _set_paused(paused: bool) -> void:
	_ai_paused = paused
	if _pause_overlay != null:
		_pause_overlay.visible = paused
	if _pause_btn != null:
		_pause_btn.text = Locale.t("game.continue_btn" if paused else "game.pause_btn", {},
				"Continue" if paused else "Pause")


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if _result_shown or (_confirm_overlay != null and is_instance_valid(_confirm_overlay)):
		return
	if _pause_overlay != null:
		_set_paused(not _ai_paused)
		get_viewport().set_input_as_handled()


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
	if _confirm_overlay != null and is_instance_valid(_confirm_overlay):
		return
	# PK 中途退出要付冷却代价（源 AbandonPenalty）：弹窗里先如实告知要等多少秒
	var penalty := 0
	if _pk_flow and not _result_shown:
		penalty = Meta.abandon_seconds_if_now()
	var pk_warn := penalty > 0
	# 弹确认时先冻结对战（计时与 AI 都停），并收起暂停菜单，只留一个干净弹窗
	var was_paused := _ai_paused
	_set_paused(true)
	if _pause_overlay != null:
		_pause_overlay.visible = false
	var holder := Control.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_STOP
	holder.z_index = 70
	add_child(holder)
	_confirm_overlay = holder
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.62)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	holder.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_PASS
	holder.add_child(center)
	var panel := UI.dialog_panel(minf(460.0, get_viewport_rect().size.x - 56.0))
	center.add_child(panel)
	var v := UI.vbox(12)
	panel.add_child(v)
	var title := UI.title(Locale.t("game.confirm_exit_pk_title" if pk_warn else "game.confirm_exit_title",
			{}, "Abandon match?" if pk_warn else "Leave the battle?"), UI.FS_H3, UI.GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var msg := UI.multiline_label(
			Locale.t("game.confirm_exit_pk_content" if pk_warn else "game.confirm_exit_content",
					{"seconds": str(penalty)}, "Leaving will lose this game's progress."),
			UI.FS_SMALL, UI.TEXT_DIM)
	msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(msg)
	var row := UI.hbox(12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var no := UI.button(Locale.t("common.cancel", {}, "Cancel"))
	no.custom_minimum_size = Vector2(150, UI.touch_min_h(46))
	no.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	no.pressed.connect(func() -> void:
		if is_instance_valid(holder):
			holder.queue_free()
		_confirm_overlay = null
		if was_paused:
			# 从暂停菜单进来的：取消后退回暂停菜单
			if _pause_overlay != null:
				_pause_overlay.visible = true
		else:
			_set_paused(false))
	row.add_child(no)
	var yes := UI.accent_button(Locale.t("game.confirm_exit_action" if pk_warn else "common.confirm",
			{}, "Confirm"), "danger", UI.FS_BODY)
	yes.custom_minimum_size = Vector2(150, UI.touch_min_h(46))
	yes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	yes.pressed.connect(func() -> void:
		if is_instance_valid(holder):
			holder.queue_free()
		_confirm_overlay = null
		if pk_warn:
			Meta.record_abandon()
		_set_paused(false)
		Router.go("menu"))
	row.add_child(yes)
	v.add_child(row)


## 战场承载面板：常驻的暗色槽。早先只在空场时画槽，出牌后卡牌看着悬在半空。
func _make_zone() -> PanelContainer:
	var zone := PanelContainer.new()
	zone.set_script(preload("res://scripts/ui/battle_zone.gd"))
	# 2026-12-27 主次重构：空场不再用「深色填充 + 金边」大盒子把画面切成多条横带。
	# 常态几乎全透、无描边，让水彩牌桌背景连续；随从牌本身有卡面边界，空场只留
	# 一行弱化提示（见 _refresh_board）。zone 仍是完整的放置/裁剪区域，高度不变。
	# 2026-12-27：用户嫌「战场背景总有一层朦胧灰黑的半透明」。那其实是这块 10% 深色
	# 底板在半透明雾带上的矩形叠加，把自然的雾切出一条硬边。改成完全无底板，
	# 战场上只剩水彩背景本身，牌和随从直接浮在上面。
	zone.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	# EXPAND：两片战场把整页的剩余高度吃干净，底部手牌带才能紧贴战场。
	# 之前是 SHRINK_CENTER，VBox 把余量留在中间，就出现「战场和手牌之间一大条空白」。
	zone.size_flags_vertical = Control.SIZE_EXPAND_FILL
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


func _schedule_layout_rows() -> void:
	if _layout_queued or _in_layout:
		return
	_layout_queued = true
	_layout_rows.call_deferred()


func _layout_rows() -> void:
	_layout_queued = false
	if _opp_board == null or _my_board == null:
		return
	# 固定行（英雄条 / 对手手牌 / 中线 / 手牌 / 操作条）高度不写在常量里，
	# 直接从各自的最小高度求和：改文案或换字体时不会突然把底部顶出屏幕。
	var root := _opp_zone.get_parent() as VBoxContainer
	if root == null:
		return
	var sep := float(root.get_theme_constant("separation"))
	# 与 _build_ui 的上下 margin（各 8）保持一致。
	var avail := get_viewport_rect().size.y - 16.0     # 上下各 8 的外边距
	# 固定行（英雄条 / 对手手牌 / 中线 / 底栏）按真实最小高度求和；
	# 手牌区高度已由 _sync_hand_height 限定在预算内；剩下的高度平分给两片战场。
	# 战场区与手牌区都是「只认分配值」的容器，内容再高也不会把底栏顶出视口。
	# 只统计可见子项（短屏隐藏了对手手牌行，不能把它的最小高/间距算进去）
	var vis_n := 0
	for c in root.get_children():
		if c is Control and (c as Control).visible:
			vis_n += 1
	var fixed := sep * float(maxi(vis_n - 1, 0))
	for c in root.get_children():
		if c == _opp_zone or c == _my_zone:
			continue
		var ctl := c as Control
		if not ctl.visible:
			continue
		fixed += ctl.get_combined_minimum_size().y
	# 下限 24：极端紧的 720p 下固定行已占满时仍能把底栏留在视口内。
	# 用 floor 取整（不是四舍五入）：2×bh 永远不超过 avail-fixed，
	# 不会因 0.5px 进位把整页多顶出 1px；也不要用「量完再压」那套，
	# 会在 94.5/93.5 之间来回震荡。
	# 另留 8px 余量：字号在布局完成后还可能多量出几像素，留白比顶出底栏安全。
	# 2026-12-27：上限 220 -> 240；手牌分档收缩后，720p 战场可拿到约 160，
	# 高屏/平板则允许战场更大，随从交换区成为视觉主体。
	var bh := clampf(floorf((avail - fixed - 8.0) * 0.5), 24.0, 240.0)
	_in_layout = true
	if absf(_opp_zone.custom_minimum_size.y - bh) > 0.25:
		_opp_zone.custom_minimum_size = Vector2(0, bh)
	if absf(_my_zone.custom_minimum_size.y - bh) > 0.25:
		_my_zone.custom_minimum_size = Vector2(0, bh)
	_in_layout = false
	if absf(bh - _zone_h) > 4.0:
		_zone_h = bh
		# 战场高度变化超过 4px：重排随从牌尺寸，避免牌被战场区裁掉半边
		if engine != null and get_viewport_rect().size.y <= 760.0:
			_refresh_board(_opp_board, engine.state.player(_opp_pid), false)
			_refresh_board(_my_board, engine.state.player(_my_pid), true)
	# 视口尺寸稳定后校正手牌：进战斗的首帧里视口还没量好，_hand_size_for 会把牌算小
	# （联机主机最明显：牌变小、整排偏左）。这里发现与实际差 >2px 就重算一次。
	if engine != null and _hand_row != null and _hand_row.get_child_count() > 0:
		var me := engine.state.player(_my_pid)
		if me != null and not me.hand.is_empty():
			var want := _hand_size_for(me.hand.size())
			var cur := 0.0
			for ch in _hand_row.get_children():
				if ch is CardView:
					cur = (ch as CardView).size.x
					break
			if cur > 0.0 and absf(cur - want.x) > 2.0:
				_refresh_hand()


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
	# 伤害数字：标题字体 + 深色描边 + 背后星芒，压在任何卡面/背景上都清楚
	var lb := UI.title(text, UI.FS_H2, col)
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.position = pos - Vector2(80, 22)
	lb.size = Vector2(160, 40)
	lb.pivot_offset = Vector2(80, 20)
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lb.z_index = 32
	lb.add_theme_constant_override("outline_size", 8)
	lb.add_theme_color_override("font_outline_color", Color(0.04, 0.03, 0.03, 0.92))
	lb.scale = Vector2(0.4, 0.4)
	_fx_layer.add_child(lb)
	BattleVfx.star(_fx_layer, pos, 96.0, Color(col.lightened(0.35), 0.8), 0.22)
	var tw := create_tween()
	tw.tween_property(lb, "scale", Vector2(1.28, 1.28), 0.12) \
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
	if damage <= 0:
		return
	_screen_shake(clampf(2.0 + float(damage) * 0.8, 2.0, 10.0))


func _screen_shake(amp: float) -> void:
	if amp <= 0.0 or not bool(SaveData.get_setting("motion", true)):
		return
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
	# 冲刺拖尾：宽晕 + 亮芯两层光束，再在起步处亮一下
	if _fx_layer != null:
		BattleVfx.trail(_fx_layer, _fx_local(here), _fx_local(there), Color(1.0, 0.92, 0.74, 0.62), 26.0, 0.3)
		BattleVfx.trail(_fx_layer, _fx_local(here), _fx_local(there), Color(1.0, 0.98, 0.94, 0.95), 10.0, 0.22)
		BattleVfx.glow(_fx_layer, _fx_local(here), 46.0, 130.0, Color(1.0, 0.9, 0.7, 0.5), 0.24)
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
		kt.tween_property(tgt_ctl, "position", tbase + dir * 14.0, 0.06) \
				.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		kt.tween_property(tgt_ctl, "position", tbase, 0.12) \
				.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


## 冲击环：命中瞬间一圈光扩散，颜色区分受伤/治疗
func _impact(pos: Vector2, color: Color, radius: float = 16.0) -> void:
	if _fx_layer == null or pos == Vector2.ZERO:
		return
	# 三层：柔光爆闪 → 四角星芒 → 噪声冲击环（带内圈余晖）
	var p := _fx_local(pos)
	BattleVfx.glow(_fx_layer, p, radius * 8.0, radius * 15.0, Color(color.lightened(0.25), 0.6), 0.4)
	BattleVfx.star(_fx_layer, p, radius * 7.0, Color(1.0, 0.96, 0.84, 0.9), 0.34, randf_range(-0.5, 0.5))
	BattleVfx.shockwave(_fx_layer, p, radius * 12.0, color, 0.44, 0.09, 0.4)
	BattleVfx.shockwave(_fx_layer, p, radius * 6.6, Color(1, 1, 1, 0.5), 0.3, 0.14, 0.2, 0.03)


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
	var p := _fx_local(pos)
	# 水墨消散：深色墨烟外扩 + 不规则墨斑泼溅 + 暗金余环 + 金屑飞散
	BattleVfx.smoke(_fx_layer, p, Color(0.03, 0.035, 0.05, 0.8), 6, 30.0, 30.0, 0.95, 120.0, false)
	BattleVfx.ink(_fx_layer, p, 170.0, Color(0.03, 0.04, 0.06, 0.75), 0.7, false, randf_range(-0.6, 0.6))
	BattleVfx.shockwave(_fx_layer, p, 140.0, Color(0.9, 0.78, 0.58, 0.7), 0.45, 0.08, 0.45)
	BattleVfx.sparks(_fx_layer, p, Color(0.96, 0.8, 0.5, 0.95), 18, 200.0, 20.0, 0.0, TAU, 0.7)
	BattleVfx.glow(_fx_layer, p, 40.0, 130.0, Color(0.9, 0.75, 0.5, 0.35), 0.45)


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
	sb.bg_color = Color(0.18, 0.23, 0.30, 0.96)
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


# ── 表现层增强：飞卡 / 法术爆发 / 英雄技能 / 受击火花 / 英雄武器 ────────

func _collect_hand_anchors() -> void:
	_hand_anchors.clear()
	if _hand_row == null or not is_instance_valid(_hand_row):
		return
	for child in _hand_row.get_children():
		if child is CardView and (child as CardView).card != null:
			var cv := child as CardView
			_hand_anchors[cv.card.uid] = cv.get_global_rect()


## 手牌里某张 uid 的视图（出牌前拿起飞点用）
func _hand_view_of(uid: String) -> CardView:
	if _hand_row == null or not is_instance_valid(_hand_row):
		return null
	for ch in _hand_row.get_children():
		if ch is CardView and ch.visible and ch.card != null and str(ch.card.uid) == uid:
			return ch
	return null


## 受击/爆发火花：菱形碎光四散淡出
func _sparks(global_pos: Vector2, col: Color, count: int = 10) -> void:
	if _fx_layer == null or global_pos == Vector2.ZERO:
		return
	BattleVfx.sparks(_fx_layer, _fx_local(global_pos), col, count, 200.0, 22.0)


## 整屏染色闪一下：法术/技能的瞬时气氛，不遮住操作
func _screen_flash(col: Color, alpha: float = 0.16, dur: float = 0.32) -> void:
	if _fx_layer == null:
		return
	var fl := ColorRect.new()
	fl.color = Color(col.r, col.g, col.b, 0.0)
	fl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fl.z_index = 25
	_fx_layer.add_child(fl)
	var tw := create_tween()
	tw.tween_property(fl, "color:a", alpha, 0.06)
	tw.tween_property(fl, "color:a", 0.0, dur)
	tw.tween_callback(fl.queue_free)


## 居中大字宣告（法术牌名 / 英雄技能名）：放大回弹 -> 上浮淡出
func _announce(text: String, col: Color) -> void:
	if _fx_layer == null or text == "":
		return
	# 新的宣告出现：立刻移除旧的宣告组（连发法术时不会两行大字叠在一起）
	for old in _announce_nodes:
		if is_instance_valid(old):
			old.queue_free()
	_announce_nodes.clear()
	var vp := get_viewport_rect().size
	var cx := vp.x * 0.5
	var by := vp.y * 0.30
	# 背后柔光 + 上下两道展开的描金细线，像一枚悬空的铭牌
	BattleVfx.glow(_fx_layer, Vector2(cx, by + 22.0), 120.0, 520.0, Color(col, 0.30), 0.85)
	var lb := UI.title(text, UI.FS_H2, col)
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.custom_minimum_size = Vector2(420, 0)
	lb.size = Vector2(420, 40)
	lb.position = Vector2(cx - 210.0, by)
	lb.pivot_offset = Vector2(210, 20)
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lb.z_index = 28
	lb.add_theme_constant_override("outline_size", 6)
	lb.add_theme_color_override("font_outline_color", Color(0.03, 0.03, 0.05, 0.9))
	lb.modulate = Color(1, 1, 1, 0.0)
	lb.scale = Vector2(0.72, 0.72)
	_fx_layer.add_child(lb)
	_announce_nodes.append(lb)
	for i in 2:
		var rule := ColorRect.new()
		rule.color = Color(col, 0.0)
		rule.size = Vector2(160, 2)
		rule.position = Vector2(cx - 80.0, by + (46.0 if i == 0 else -8.0))
		rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rule.z_index = 27
		_fx_layer.add_child(rule)
		_announce_nodes.append(rule)
		var rt := rule.create_tween()
		rt.tween_property(rule, "color:a", 0.85, 0.16)
		rt.tween_property(rule, "size:x", 300.0, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		rt.parallel().tween_property(rule, "position:x", cx - 150.0, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		rt.tween_interval(0.35)
		rt.tween_property(rule, "color:a", 0.0, 0.3)
		rt.tween_callback(rule.queue_free)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(lb, "modulate:a", 1.0, 0.14)
	tw.tween_property(lb, "scale", Vector2(1.08, 1.08), 0.24) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(lb, "position:y", lb.position.y - 18.0, 0.9) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.chain().tween_property(lb, "modulate:a", 0.0, 0.32).set_delay(0.62)
	tw.chain().tween_callback(lb.queue_free)


## 出牌动效：幽灵卡面从手牌位沿光迹飞到落点；随从落战场、法术中场爆开、武器落入英雄条
func _play_card_fx(ev: Dictionary) -> void:
	if _fx_layer == null or engine == null:
		return
	var who := str(ev.get("player", ""))
	var mine := who == _my_pid
	var uid := str(ev.get("uid", ""))
	var base := str(ev.get("card", ""))
	var tmpl := Database.template(base)
	if tmpl == null:
		return
	var vp := get_viewport_rect().size
	# 起点：我方优先用「出牌前一瞬」抓的矩形（牌还在抬起的选中态），
	# 其次退回动作前捕获的手牌 anchor；对手手牌不可见，从其英雄条/手牌区飞出
	var from := Vector2(vp.x * 0.5, vp.y + 60.0)
	var from_size := Vector2(92.0, 130.0)
	if mine and _pre_play_rects.has(uid):
		var pre: Rect2 = _pre_play_rects[uid]
		from = pre.get_center()
		from_size = pre.size
		_pre_play_rects.erase(uid)
	elif mine and _hand_anchors.has(uid):
		var hr: Rect2 = _hand_anchors[uid]
		from = hr.get_center()
		from_size = hr.size
	elif not mine:
		if _opp_hand_row != null and is_instance_valid(_opp_hand_row) and _opp_hand_row.visible:
			from = _opp_hand_row.get_global_rect().get_center()
		elif _opp_panel != null and is_instance_valid(_opp_panel):
			from = _opp_panel.get_global_rect().get_center()
	# 终点
	var to := Vector2(vp.x * 0.5, vp.y * 0.52)
	var kind := "spell"
	if tmpl.is_minion():
		kind = "minion"
		var row_c: Control = _my_board if mine else _opp_board
		if row_c != null:
			to = row_c.get_global_rect().get_center()
	elif tmpl.is_weapon():
		kind = "weapon"
		var hp: Control = _my_panel if mine else _opp_panel
		if hp != null:
			to = hp.get_global_rect().get_center()
	# 只有「玩家从手牌亲手打出的那张」才有手牌矩形/锚点；
	# 效果连锁打出的牌既没有起点也没有参照，硬飞反而多出一张牌在空中飘。
	var direct := mine and (_pre_play_rects.has(uid) or _hand_anchors.has(uid))
	if mine and kind == "minion" and direct:
		# 告诉 _refresh_board：这次新上场的随从先别长出来，等幽灵卡落定
		_incoming_armed = true
		_incoming_until = Time.get_ticks_msec() + 640
	var a := _fx_local(from)
	var b := _fx_local(to)
	# 起点→终点：宽晕 + 亮芯两层光束
	BattleVfx.trail(_fx_layer, a, b, Color(UI.GOLD_BRIGHT, 0.55), 28.0, 0.34)
	BattleVfx.trail(_fx_layer, a, b, Color(1.0, 0.97, 0.9, 0.9), 9.0, 0.26)
	# 幽灵卡面：三段式出牌 —— ①先垂直弹起（比手牌折叠态再高 20%）
	# ②带弧线甩向落点 ③落到格子上时收小、淡出，交给战场里长出来的那张牌。
	# 我方用整张手牌尺寸 + hand 样式（插画/费用/名字都在），飞出去认得清是哪张；
	# 对手手牌不可见，仍用小卡。
	# 只有「玩家亲手打出的那张」或对手的牌才画飞行幽灵卡；
	# 效果连锁打出的牌没有起点也没有参照，硬飞只会多一张没人点的牌飘在空中。
	if direct or not mine:
		var ghost := CardView.new()
		if mine:
			ghost.setup(tmpl, "hand", false)
			ghost.resize_to(from_size)
		else:
			ghost.setup(tmpl, "small", false)
			ghost.resize_to(Vector2(92, 130))
		ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ghost.z_index = 30
		var gsize := ghost.size
		ghost.pivot_offset = gsize * 0.5
		var p0 := a - gsize * 0.5
		var p2 := b - gsize * 0.5
		# 控制点：先上顶（弹起）再横向推进，形成「举起来 → 甩出去」的弧
		var p1 := p0 + (p2 - p0) * 0.30 - Vector2(0.0, gsize.y * (0.30 if mine else 0.10))
		ghost.position = p0
		ghost.modulate = Color(1.15, 1.1, 1.02, 0.98)
		_fx_layer.add_child(ghost)
		var fly_t := 0.34 if mine else 0.24
		var end_s := 0.78 if kind == "minion" else 1.24
		var tw := create_tween()
		tw.tween_method(func(t: float) -> void:
			var u := 1.0 - t
			ghost.position = p0 * (u * u) + p1 * (2.0 * u * t) + p2 * (t * t)
			# 中段鼓到 1.12（被举起来的那一下），末段收到战场比例
			var rise := 1.0 + 0.12 * sin(minf(t / 0.5, 1.0) * PI * 0.5)
			var sc := lerpf(rise, end_s, smoothstep(0.52, 1.0, t))
			ghost.scale = Vector2(sc, sc)
			ghost.rotation = lerpf(0.06, 0.0, minf(t * 2.2, 1.0))
		, 0.0, 1.0, fly_t).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tw.tween_property(ghost, "modulate:a", 0.0, 0.12)
		tw.tween_callback(ghost.queue_free)
	# 落点爆发
	var tint := UI.class_color(tmpl.owner)
	var finish := func() -> void:
		if _fx_layer == null or not is_instance_valid(_fx_layer):
			return
		var t := _fx_local(to)
		match kind:
			"spell":
				var ta := tint
				var tb := tint.lightened(0.45)
				var is_yinyang := str(tmpl.owner) == "yinyangjia"
				if is_yinyang:
					# 阴阳家专属：旋转太极（阳暖金白 / 阴紫）+ 圆外五行水纹 + 泉涌光尘
					# 深墨圆台垫底 → 太极（紫阴 / 米白阳）旋转 → 圆外五行水纹；不叠白环不盖中心
					BattleVfx.ink_disc(_fx_layer, t, 520.0, Color(0.03, 0.024, 0.065, 0.9), 1.12)
					BattleVfx.vortex(_fx_layer, t, 470.0, ta, Color(1.0, 0.93, 0.76, 1.0), 1, 1.08, 0.85, 0.02)
					BattleVfx.motes(_fx_layer, t, Color(ta.lightened(0.35), 0.9), 24, 122.0, 160.0, 1.15, 15.0)
					BattleVfx.ink(_fx_layer, t, 300.0, Color(ta, 0.10), 0.65, true, randf_range(0.0, TAU))
					BattleVfx.ink(_fx_layer, t, 170.0, Color(tb, 0.04), 0.5, true, randf_range(0.0, TAU))
					# 星芒点缀在太极圆盘的斜上/斜下边缘，不盖住中心的阴阳鱼
					BattleVfx.star(_fx_layer, t + Vector2(-146, -72), 120.0, Color(1.0, 0.97, 0.86, 0.85), 0.5, 0.2)
					BattleVfx.star(_fx_layer, t + Vector2(140, 90), 104.0, Color(0.92, 0.84, 1.0, 0.85), 0.5, -0.3)
					BattleVfx.glow(_fx_layer, t, 40.0, 200.0, Color(ta.lightened(0.2), 0.08), 0.6)
					_screen_flash(tint, 0.06, 0.42)
				else:
					BattleVfx.vortex(_fx_layer, t, 520.0, ta, tb, 0, 0.95, 1.15)
					BattleVfx.sparks(_fx_layer, t, tb, 24, 250.0, 22.0)
					BattleVfx.ink(_fx_layer, t, 360.0, Color(ta, 0.34), 0.6, true, randf_range(0.0, TAU))
					BattleVfx.ink(_fx_layer, t, 210.0, Color(tb, 0.38), 0.5, true, randf_range(0.0, TAU))
					BattleVfx.shockwave(_fx_layer, t, 340.0, Color(1, 1, 1, 0.7), 0.44, 0.08, 0.35)
					BattleVfx.star(_fx_layer, t, 260.0, Color(1.0, 0.97, 0.86, 0.9), 0.5)
					BattleVfx.glow(_fx_layer, t, 60.0, 320.0, Color(ta.lightened(0.2), 0.4), 0.6)
					_screen_flash(tint, 0.13, 0.42)
				_announce(Locale.card_name(tmpl), tint.lightened(0.35))
			"weapon":
				BattleVfx.slash(_fx_layer, t, -PI * 0.5 + 0.35, 240.0, Color(1.0, 0.93, 0.72, 0.95), 0.42)
				BattleVfx.shockwave(_fx_layer, t, 260.0, UI.GOLD_BRIGHT, 0.5, 0.09, 0.3)
				BattleVfx.star(_fx_layer, t, 200.0, Color(1.0, 0.96, 0.84, 0.95), 0.4)
				BattleVfx.sparks(_fx_layer, t, UI.GOLD_BRIGHT, 18, 200.0, 18.0)
				_screen_flash(UI.GOLD, 0.10, 0.28)
				_announce(Locale.card_name(tmpl), UI.GOLD_BRIGHT)
			_:
				# 随从入场：八卦符阵 + 冲击环 + 金光尘 + 星芒
				BattleVfx.runes(_fx_layer, t, 168.0, Color(UI.GOLD_BRIGHT, 0.92), 0.9, 0.4, 0.5)
				BattleVfx.shockwave(_fx_layer, t, 180.0, UI.GOLD_BRIGHT, 0.5, 0.10, 0.3)
				BattleVfx.glow(_fx_layer, t, 36.0, 150.0, Color(UI.GOLD_BRIGHT, 0.5), 0.48)
				BattleVfx.motes(_fx_layer, t, Color(UI.GOLD_BRIGHT, 0.92), 14, 38.0, 70.0, 0.85, 14.0)
				BattleVfx.sparks(_fx_layer, t, UI.GOLD, 14, 160.0, 16.0)
				BattleVfx.star(_fx_layer, t, 150.0, Color(1, 0.96, 0.85, 0.9), 0.32)
	# 落点爆发与随从「长出来」都对齐幽灵卡落定的那一帧
	# （飞行 0.34s，别再提前 0.23s 就炸，否则牌还在空中场上已经站好了）
	var tm := get_tree().create_timer(0.34 if (mine and direct) else 0.24, true, false, true)
	tm.timeout.connect(func() -> void:
		if is_instance_valid(_incoming_view):
			var iv := _incoming_view
			iv.pivot_offset = iv.size * 0.5
			iv.scale = Vector2(0.94, 0.94)
			iv.modulate.a = 0.0
			var ltw := create_tween()
			ltw.set_parallel(true)
			ltw.tween_property(iv, "scale", Vector2.ONE, 0.16) \
					.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			ltw.tween_property(iv, "modulate:a", 1.0, 0.10)
			var s3: Dictionary = _board_seen.get(_my_pid, {})
			s3[str(iv.card.uid)] = true
			_board_seen[_my_pid] = s3
			_incoming_view = null
		_incoming_armed = false
		finish.call())


## 英雄技能释放：英雄条金色脉冲 + 头像处双环与火花 + 居中技能名
func _hero_power_fx(pid: String) -> void:
	if _fx_layer == null or engine == null:
		return
	var p := engine.state.player(pid)
	var holder: Control = _my_panel if pid == _my_pid else _opp_panel
	if holder == null or p == null or not is_instance_valid(holder):
		return
	var rect := holder.get_global_rect()
	# 英雄条金色脉冲
	var glow_rect := ColorRect.new()
	glow_rect.position = _fx_local(rect.position)
	glow_rect.size = rect.size
	glow_rect.color = Color(UI.GOLD_BRIGHT, 0.0)
	glow_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow_rect.z_index = 14
	_fx_layer.add_child(glow_rect)
	var gt := create_tween()
	gt.tween_property(glow_rect, "color:a", 0.20, 0.1)
	gt.tween_property(glow_rect, "color:a", 0.0, 0.55)
	gt.tween_callback(glow_rect.queue_free)
	var avatar_c := Vector2(rect.position.x + 30.0, rect.get_center().y)
	var ap := _fx_local(avatar_c)
	# 八卦符阵在头像处旋转展开 + 两重冲击环 + 柔光/星芒
	BattleVfx.runes(_fx_layer, ap, 150.0, Color(UI.GOLD_BRIGHT, 0.95), 0.95, 0.6, 0.45)
	BattleVfx.shockwave(_fx_layer, ap, 150.0, UI.GOLD_BRIGHT, 0.55, 0.10, 0.3)
	BattleVfx.shockwave(_fx_layer, ap, 250.0, Color(UI.GOLD, 0.8), 0.75, 0.06, 0.35, 0.1)
	BattleVfx.glow(_fx_layer, ap, 50.0, 190.0, Color(UI.GOLD_BRIGHT, 0.42), 0.6)
	BattleVfx.star(_fx_layer, ap, 190.0, Color(1.0, 0.97, 0.86, 0.82), 0.42)
	BattleVfx.sparks(_fx_layer, ap, Color(UI.GOLD_BRIGHT, 0.95), 16, 150.0, 16.0)
	# 光尘：沿整条英雄条升腾 + 头像上方一束细密光点
	BattleVfx.motes(_fx_layer, ap, Color(UI.GOLD_BRIGHT, 0.95), 22, maxf(rect.size.x * 0.30, 90.0), 64.0, 1.1, 14.0)
	BattleVfx.motes(_fx_layer, ap, Color(1.0, 0.98, 0.9, 0.95), 14, 26.0, 92.0, 0.95, 11.0)
	# 整屏轻金闪
	_screen_flash(UI.GOLD, 0.10, 0.26)
	var h := p.hero
	var power_name := Locale.hero_power_name(h) if h != null else Locale.t("game.log_hero_power", {"skill": ""}, "Hero Power")
	_announce(power_name, UI.GOLD_BRIGHT)


## 英雄用武器攻击：面板闪光 + 金色兵刃光迹直冲目标
func _hero_attack_fx(who: String, tgt_uid: String) -> void:
	if _fx_layer == null or engine == null:
		return
	var holder: Control = _my_panel if who == _my_pid else _opp_panel
	if holder == null or not is_instance_valid(holder):
		return
	var from := holder.get_global_rect().get_center()
	var to := _fx_pos(tgt_uid)
	if to == Vector2.ZERO:
		return
	var a := _fx_local(from)
	var b := _fx_local(to)
	# 金色兵刃光迹：宽晕 + 亮芯 + 起点爆闪
	BattleVfx.trail(_fx_layer, a, b, Color(1.0, 0.86, 0.55, 0.65), 34.0, 0.32)
	BattleVfx.trail(_fx_layer, a, b, Color(1.0, 0.98, 0.92, 0.95), 10.0, 0.24)
	BattleVfx.glow(_fx_layer, a, 50.0, 180.0, Color(UI.GOLD_BRIGHT, 0.6), 0.32)
	BattleVfx.star(_fx_layer, a, 170.0, Color(1.0, 0.96, 0.84, 0.9), 0.32)
	var base_mod := holder.modulate
	var pt := create_tween()
	pt.tween_property(holder, "modulate", Color(1.7, 1.55, 1.3), 0.06)
	pt.tween_property(holder, "modulate", base_mod, 0.22)
	BattleVfx.star(_fx_layer, b, 230.0, Color(1.0, 0.96, 0.82, 0.95), 0.38)
	BattleVfx.shockwave(_fx_layer, b, 180.0, UI.GOLD_BRIGHT, 0.44, 0.10, 0.3)
	BattleVfx.sparks(_fx_layer, b, UI.GOLD_BRIGHT, 14, 180.0, 18.0)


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
	# 不再 EXPAND：英雄信息整体靠左连成一片（旧写法把名字拉满整条，
	# 「老子」和后面的血量/牌组被推到屏幕两端，看着像两条互不相干的横带）。
	name_line.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	name_line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var name_l := UI.label(Locale.hero_name(p.hero), UI.FS_BODY, UI.TEXT)
	# 固定一段宽度：否则名字列会把同一行里的血量/牌组挤到看不见
	name_l.custom_minimum_size = Vector2(64, 0)
	name_l.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_l.clip_text = true
	_ink(name_l, 4)
	name_line.add_child(name_l)
	var compact_hero := get_viewport_rect().size.y <= 760.0
	# 昵称：对手＝本局随机匿名昵称（联机为「对手」）；我方＝账号昵称，没有就显示「你」
	var nick_text := _opp_nick if not mine else (Api.player_name if Api.player_name != "" else Locale.t("common.you", {}, "你"))
	if nick_text != "":
		var nick_l := UI.label("· " + nick_text, UI.FS_TINY, UI.TEXT)
		nick_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		nick_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if mine and compact_hero:
			# HUD 左端只有 500 宽，沙盒账号昵称较长（如「线上沙盒A_齐之孙膑」）会把
			# 后面的血量/能量豆挤出去，这里限宽 + 省略号，保证能量豆永远露出来。
			nick_l.custom_minimum_size = Vector2(92, 0)
			nick_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			nick_l.clip_text = true
		_ink(nick_l, 4)
		name_line.add_child(nick_l)
	name_line.add_child(UI.badge(str(p.health), 34,
			Color("#7a2a1e") if mine else UI.BLOOD.darkened(0.3), UI.TEXT, UI.FS_SMALL))
	if p.armor > 0:
		name_line.add_child(UI.badge(str(p.armor), 24, Color("#2f4a6b"), UI.TEXT, UI.FS_TINY))
	# 牌库余量徽章：玩家此前只能从元数据小字里看到递减的数字，
	# ≤5 张变红——「后期没牌」要有预警而不是疲劳了才发现。
	var deck_left := p.deck.size()
	var deck_col := Color("#2f4a6b") if deck_left > 5 else Color("#7a2b22")
	var vp_hero := get_viewport_rect().size
	if compact_hero:
		# 短屏紧凑条：敌我完全同一套组件 —— 法力水晶、速览文字、英雄技能名；
		# 对手额外在条内展示「可见的手牌背」，不再因为高度紧就把对手显示砍没。
		if mine:
			# 我方英雄在左下角走两行：上行只放身份（名字/昵称/血量），
			# 能量豆与牌库/手牌挪到下行（见函数末尾），一行塞不下 10 颗水晶。
			pass
		else:
			var roomy_w := vp_hero.x >= 760.0
			var quick_col := Color("#ffb3a7") if deck_left <= 5 else UI.GOLD
			var quick_text := "牌组 %d · 手牌 %d · 法力 %d/%d" % [
					deck_left, p.hand.size(), p.mana, p.max_mana]
			var quick_w := 190.0
			if not roomy_w:
				# 窄屏用短标签，把宽度让给牌背
				quick_text = "牌%d·手%d·法%d/%d" % [deck_left, p.hand.size(), p.mana, p.max_mana]
				quick_w = 104.0
			if roomy_w:
				name_line.add_child(_mana_pips(p))
			var quick := UI.label(quick_text, UI.FS_TINY, quick_col)
			quick.clip_text = true
			# 固定一段宽度：名字列是定宽，若这里最小宽为 0 会被挤成 0 宽看不见
			quick.custom_minimum_size = Vector2(quick_w, 0)
			quick.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			_ink(quick, 4)
			name_line.add_child(quick)
			if roomy_w:
				name_line.add_child(_skill_chip(p))
			name_line.add_child(_mini_hand_backs(p.hand.size()))
	else:
		var deck_badge := UI.badge(Locale.t("game.deck", {}, "Deck") + " " + str(deck_left),
				72, deck_col, UI.TEXT if deck_left > 5 else Color("#ffb3a7"), UI.FS_TINY)
		name_line.add_child(deck_badge)
	row.add_child(name_line)
	box.add_child(row)
	if compact_hero:
		if mine:
			# 左下角第二行：10 颗法力水晶（当前可用亮蓝 / 未充能深蓝）+ 牌库·手牌
			var r2 := UI.hbox(8)
			r2.add_child(_mana_pips(p))
			var q := UI.label("牌%d·手%d" % [deck_left, p.hand.size()],
					UI.FS_TINY, Color("#ffb3a7") if deck_left <= 5 else UI.GOLD)
			q.clip_text = true
			q.custom_minimum_size = Vector2(76, 0)
			q.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			_ink(q, 4)
			r2.add_child(q)
			box.add_child(r2)
		return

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
	_ink(info_l, 4)
	box.add_child(info_l)

	# 法力水晶：宽度够（平板/横屏）才画 10 颗，手机上一律用上面的 x/y 文字，避免挤成一排竖条
	if get_viewport_rect().size.x >= 620:
		box.add_child(_mana_pips(p))


## 法力水晶行（10 颗）：敌我同一规格同一配色，当前可用亮蓝、空槽深蓝。
func _mana_pips(p: PlayerState) -> Control:
	var pips := UI.hbox(3)
	pips.alignment = BoxContainer.ALIGNMENT_END
	pips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for i in BattleRules.MAX_MANA:
		var pip := Panel.new()
		# 2026-12-27：用户反馈「看不到能量豆」。原来空槽 #3a485c 压在半透明深底上
		# 几乎与背景同色，只看得见已充能的那几颗。这里把三档全部提亮一档并加大 1px。
		var col := Color("#4b5c72")
		if i < p.mana:
			col = Color("#63b8f5")
		elif i < p.max_mana:
			col = Color("#3f6f92")
		pip.add_theme_stylebox_override("panel", UI.stylebox(col, UI.R_SM, Color(0, 0, 0, 0.25), 1, 0))
		pip.custom_minimum_size = Vector2(11, 9)
		pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pips.add_child(pip)
	return pips


## 英雄技能名小签：敌我英雄条都显示，让对手也有可读的技能信息
func _skill_chip(p: PlayerState) -> Control:
	var h := UI.hbox(4)
	h.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var star := UI.label("✦", UI.FS_TINY, UI.GOLD_BRIGHT)
	star.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(star)
	var skill_name := Locale.hero_power_name(p.hero) if p.hero != null else ""
	# 不设 clip_text：裁剪标签在 HBox 里最小宽为 0，会被前面的 EXPAND 名字列挤成 0 宽只剩一个 ✦
	var nm := UI.label("%s(%d)" % [skill_name, BattleRules.HERO_POWER_COST], UI.FS_TINY, UI.GOLD)
	nm.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(nm)
	return h


## 对手手牌背（紧凑条内）：最多 5 张 + 「+N」，让玩家看到对手握了几张牌。
## 2026-12-27：18×25 太小（用户反馈对手手牌看不清），放大到 22×30。
func _mini_hand_backs(count: int) -> Control:
	var h := UI.hbox(3)
	h.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shown := mini(count, 5)
	for i in shown:
		var back := CardBackView.new()
		back.setup(Meta.cardback, Vector2(22, 30))
		back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		back.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(back)
	if count > shown:
		var more := UI.label("+%d" % (count - shown), UI.FS_TINY, UI.TEXT)
		more.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		more.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(more)
	return h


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
	# 双方头像同等亮度：对手不是「陪练 NPC」，视觉上要和我方一个规格
	face.modulate = Color(1, 1, 1)
	frame.add_child(face)
	return frame


## 对手手牌：只画牌背，数量与手牌区一一对应；对手没牌时留一行提示，版面高度不跳。
## 2026-12-27：独立的「对手手牌背」横条已撤销——那是第六条横带，白占 40px。
## 对手手牌数改在顶部英雄信息条内用小牌背 + N 表示（见 _mini_hand_backs）。
## 本函数保留为兼容入口，行不存在时直接返回。
func _refresh_opp_hand() -> void:
	if _opp_hand_row == null or not is_instance_valid(_opp_hand_row):
		return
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
		# 空场提示：去框后文字是唯一的区域标识，用低对比避免像一行硬标题；
		# 我方回合空场再用金色缓慢呼吸提示「这里可以下牌」。
		var empty := UI.label(text, UI.FS_SMALL, Color(UI.TEXT_DIM, 0.5), HORIZONTAL_ALIGNMENT_CENTER)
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
			if mine and _incoming_armed and not _pre_board_uids.has(str(c.uid)) \
					and Time.get_ticks_msec() < _incoming_until:
				# 出牌飞行还在空中：这张随从先只占位、不显示，
				# 等幽灵卡落定那一刻再长出来（同一张牌不能同时出现在空中和场上）
				view.scale = Vector2(0.94, 0.94)
				view.modulate.a = 0.0
				_incoming_view = view
				continue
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
	# 2026-12-27 第八轮：用户对照斗地主指出「点选/出牌时整排又展开了」。
	# 根因不是 HandFan 的几何，而是这里每次刷新都 remove_child + queue_free 重建
	# 全部卡牌节点——节点全换一遍，随之再排一次，视觉上就是"叠放散了又合上"。
	# 现在按 uid 复用已有节点：手牌没变的牌留在原位，只有真的出/抽牌才增减节点。
	var me := engine.state.player(_my_pid)
	if me == null:
		return
	var existing: Dictionary = {}
	for child in _hand_row.get_children():
		if child is CardView:
			var cv := child as CardView
			if cv.card != null and me.find_in_hand(cv.card.uid) != null:
				existing[cv.card.uid] = cv
			else:
				_hand_row.remove_child(cv)
				cv.queue_free()
		elif child is Label:
			_hand_row.remove_child(child)
			child.queue_free()
	if me.hand.is_empty():
		var empty := UI.label(Locale.t("game.hand_empty", {}, "No cards in hand"),
				UI.FS_SMALL, Color(1, 1, 1, 0.16), HORIZONTAL_ALIGNMENT_CENTER)
		empty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_hand_row.add_child(empty)
		return
	var hand_size := _hand_size_for(me.hand.size())
	_sync_hand_height(hand_size.y, me.hand.size())
	if _hand_row.has_method("set_card_size"):
		_hand_row.call("set_card_size", hand_size.x, hand_size.y)
	# 牌窄到 100 以下时不再画规则描述：手机上那行字实际只有几 px，
	# 既看不清又挤掉卡名与身材。场上牌同样是这个理由关掉描述。
	var show_desc := hand_size.x >= 100.0
	var lift: CardView = null
	var ordered: Array = []
	for c in me.hand:
		var view: CardView = existing.get(c.uid, null) as CardView
		if view == null:
			view = CardView.new()
			view.clicked.connect(_on_hand_clicked)
			_hand_row.add_child(view)
		view.setup(c, "hand", show_desc)
		view.resize_to(hand_size)
		view.mana_available = me.mana if engine.is_my_turn(_my_pid) else -1
		view.playable = engine.can_play(_my_pid, c) or _selected_card_uid == c.uid
		view.selected = _selected_card_uid == c.uid
		if view.selected:
			lift = view
		ordered.append(view)
	# 子节点顺序必须和手牌顺序一致（z_index 是按索引给的，顺序错了层级就错）
	for i in ordered.size():
		_hand_row.move_child(ordered[i], i)
	# 选中那张交给 HandFan：只上浮 10% 牌高并置顶，其他牌位置一格不动
	if _hand_row.has_method("set_lifted"):
		_hand_row.call("set_lifted", lift)
	if _hand_row.has_method("layout_cards"):
		_hand_row.call("layout_cards")
		# 首帧 hand_box 还没被父容器量过（size 为 0/旧值），立刻排会算错位置；
		# 下一帧尺寸稳定后再排一次，否则主机进战斗时手牌会偏在左边。
		_hand_row.call_deferred("layout_cards")


## 牌底到英雄面板的呼吸位（手牌区高度 = 牌高 + 该余量）。
const HAND_BREATH := 10.0
## 左下角英雄块宽度（手牌区据此让位，手牌再按半宽回补视觉居中）
const HERO_BLOCK_W := 340.0

## 手牌区能拿到的最大高度。
## 2026-12-27：旧实现有 _hand_cap_for 按张数分档（满手压到 140 → 牌只有 83 宽），
## 结果卡图被挤成邮票、描述糊成一团。现在反过来：手牌优先拿足设计尺寸，
## 剩下的高度才交给两片战场——战场每片仍有 190 左右，而卡面是完整的。
func _hand_max_height() -> float:
	var vh := get_viewport_rect().size.y
	# 扣掉：上下边距 16 + 顶部条 46 + HUD 48 + 行间距 16 + 给两片战场的保底 280
	return clampf(vh - 424.0, 112.0, CardView.SIZE_HAND.y + HAND_BREATH)


## 兼容旧调用点：不再按张数收缩，上限就是可用高度。
func _hand_cap_for(n: int) -> float:
	return _hand_max_height()

## 手牌区高度 = 当前手牌实高 + 呼吸位，并受可用高度约束。
func _sync_hand_height(card_h: float, n: int = 1) -> void:
	if _hand_scroll == null or not is_instance_valid(_hand_scroll):
		return
	# 用视口高度而不是 self.size.y：_refresh_hand 在首帧就会调用，
	# 那时本节点可能还没被父容器量过（size.y 偏小/为 0）。
	var max_h: float = _hand_max_height()
	var want := minf(card_h + HAND_BREATH, max_h)
	if absf(_hand_scroll.custom_minimum_size.y - want) > 0.5:
		_hand_scroll.custom_minimum_size = Vector2(0, want)


## 手牌尺寸：**牌尺寸不再随张数缩**，先给满设计稿 126×203；
## 张数多/屏窄时靠 HandFan 的重叠解决（炉石同款），只有重叠到极限仍放不下才小幅缩牌。
func _hand_size_for(n: int) -> Vector2:
	# 扣掉：左右边距 24 + 左下角英雄块 340 + 行间距 10 + 余量 6
	var vw := get_viewport_rect().size.x - 24.0 - HERO_BLOCK_W - 10.0 - 6.0
	var max_h := _hand_max_height()
	var w: float = CardView.SIZE_HAND.x
	# 高度不够（矮屏）：按高度反推宽度
	if round(w * CardView.ASPECT) > max_h:
		w = clampf(float(int(max_h / CardView.ASPECT)), 70.0, CardView.SIZE_HAND.x)
	# 宽度不够：先靠重叠吸收（最多叠到 62%），仍不够才按需要缩宽度
	var room := (vw - 6.0 * float(maxi(n - 1, 0))) / float(maxi(n, 1))
	var floor_room := w * 0.38
	if room < floor_room:
		w = clampf(room / 0.38, 62.0, w)
	return Vector2(round(w), round(w * CardView.ASPECT))


## 随从尺寸：同样按可用宽度反算，最多 7 张
func _board_size_for(n: int) -> Vector2:
	var vw := maxf(size.x, get_viewport_rect().size.x) - 36.0
	#  battlefield 拿到更多高度后，随从牌也放大（108 -> 128 宽），
	# 与手牌的比例更接近，场上单位不再是「一小撮图标」。
	var max_w := 128.0
	if get_viewport_rect().size.y <= 760.0:
		# 短屏：随从牌高不得超过 _layout_rows 分给战场的实际高度（宽 = 高 / 1.32）
		var zone_budget := _zone_h if _zone_h > 0.0 else 96.0
		max_w = minf(max_w, floorf(maxf(48.0, zone_budget - 4.0) / 1.32))
	var w := clampf((vw - 8.0 * float(maxi(n, 1) - 1)) / float(maxi(n, 1)), 50.0, max_w)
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
	_pre_board_uids.clear()
	for bc in engine.state.player(_my_pid).board:
		_pre_board_uids[str(bc.uid)] = true
	var mine_cv := _hand_view_of(uid)
	if mine_cv != null:
		_pre_play_rects[uid] = mine_cv.get_global_rect()
	if not engine.play_card(_my_pid, uid, target):
		_pre_play_rects.erase(uid)
		return
	_send("play", {"uid": uid, "target": target})
	# 这里不能调 _clear_selection()：它内含 _refresh_all()，会在飞出动画之前
	# 先把战场刷新一遍、让随从按普通入场动画长出来，于是出现
	# 「牌还在空中、场上已经站好」的割裂。清状态即可，统一由 _after_action 刷新。
	_selected_card_uid = ""
	_power_targeting = false
	_selected_attacker = ""
	_pending_targets.clear()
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
	if _online:
		# 联机不做本地乐观 end：交由服务端校验当前行动权与权威回合时钟后统一广播。
		# 两端在 _apply_remote("end") 里按服务端 turnIndex 幂等收敛，彻底杜绝
		# 「本地被 has_discover 挡住但服务端已推进」或「本地已推进但服务端丢弃迟到 end」导致的相位死锁。
		_send("end", {})
		_refresh_buttons()
		return
	engine.end_turn(_my_pid)
	_send("end", {})
	_after_action()
	if not engine.state.is_ended() and not _online:
		_ai_turn()


# ── 联机：WebSocket 实时动作 + 服务器权威时钟（HTTP 长轮询仅作断线兜底） ──

func _bind_realtime() -> void:
	if not Rt.action_received.is_connected(_on_rt_action):
		Rt.action_received.connect(_on_rt_action)
	if not Rt.turn_changed.is_connected(_on_rt_turn):
		Rt.turn_changed.connect(_on_rt_turn)
	Rt.join_room(_match_id)


## 本地动作已经在本地引擎立即演化过（乐观执行），这里只负责广播给对手。
## 优先走持久 WebSocket（无新建 TCP/TLS 握手、无 HTTP 队列排队），WS 断开时才退到 HTTP submit。
func _send(type: String, data: Dictionary) -> void:
	if not _online or _match_id == "":
		return
	var caid := "%s_%d_%d" % [Api.player_id, Time.get_ticks_msec(), int(randi() % 100000)]
	var payload := {"type": type, "data": data}
	if Rt.send_action(_match_id, payload, caid):
		return
	_seq = maxi(_seq + 1, int(Time.get_unix_time_from_system() * 1000.0))
	Api.submit_action(_match_id, _seq, payload)


func _on_rt_action(match_id: String, seq: int, od_id: String, action: Dictionary, turn: Dictionary, by_server: bool, _caid: String) -> void:
	if not _online or match_id != _match_id or not is_inside_tree():
		return
	if seq > _seen_seq:
		_seen_seq = seq
	var type := str(action.get("type", ""))
	if type == "start":
		if not _is_host and _remote_seed == 0:
			var d: Dictionary = action.get("data", {}) if action.get("data") is Dictionary else {}
			_remote_seed = int(d.get("seed", 0))
		return
	# 普通动作（play/attack 等）本地已乐观执行故跳过自己回执；end 不再跳过，统一按服务端 turnIndex 幂等收敛。
	if type != "end" and od_id == Api.player_id and not by_server:
		return
	var t_idx := int(turn.get("turnIndex", 0)) if not turn.is_empty() else 0
	if engine == null:
		_early_actions.append({"type": type, "data": action.get("data", {}), "odID": od_id, "turnIndex": t_idx})
		return
	_apply_remote(type, action.get("data", {}) if action.get("data") is Dictionary else {}, od_id, t_idx)


func _on_rt_turn(match_id: String, turn: Dictionary) -> void:
	if not _online or match_id != _match_id:
		return
	var dl := float(turn.get("deadline", 0.0))
	if dl > 0.0:
		_server_deadline_ms = dl
	_server_budget_ms = maxf(1000.0, float(turn.get("budgetMs", 20000.0)))
	_server_active_odid = str(turn.get("activeOdID", ""))
	_server_turn_index = int(turn.get("turnIndex", _server_turn_index))


func _flush_early_actions() -> void:
	if _early_actions.is_empty():
		return
	var pending := _early_actions.duplicate()
	_early_actions.clear()
	for item in pending:
		_apply_remote(str(item.get("type", "")), item.get("data", {}), str(item.get("odID", "")), int(item.get("turnIndex", 0)))


## 兜底长轮询：只在 WebSocket 断开时启用；WS 在线时每 0.5s 轻睡一次，不再并发拉连接。
func _start_poll() -> void:
	if _poll_timer != null and is_instance_valid(_poll_timer):
		return
	_poll_timer = Timer.new()
	_poll_timer.wait_time = 0.5
	_poll_timer.autostart = true
	_poll_timer.timeout.connect(_poll_once)
	add_child(_poll_timer)


func _poll_once() -> void:
	if _poll_busy or not _online or _match_id == "":
		return
	_poll_busy = true
	while is_inside_tree() and _online and _match_id != "" and not _result_shown:
		if Rt.is_open():
			await get_tree().create_timer(0.5).timeout
			continue
		var actions: Array = await Api.poll_actions(_match_id, _seen_seq, 15000)
		if not is_inside_tree():
			break
		if Api.last_poll_turn is Dictionary and not Api.last_poll_turn.is_empty():
			_on_rt_turn(_match_id, Api.last_poll_turn)
		if not actions.is_empty():
			actions.sort_custom(func(a, b): return int(a.get("seq", 0)) < int(b.get("seq", 0)))
			for raw in actions:
				var seq := int(raw.get("seq", 0))
				if seq <= _seen_seq:
					continue
				_seen_seq = seq
				Rt.note_seq(_match_id, seq)
				var od_id := str(raw.get("odID", ""))
				var action: Dictionary = raw.get("action", {}) if raw.get("action") is Dictionary else {}
				var type := str(action.get("type", ""))
				if type == "start":
					continue
				# 自己的普通动作本地已执行；HTTP 兜底拉回来的服务端超时动作需要执行
				if od_id == Api.player_id and not bool(action.get("data", {}).get("auto", false)):
					continue
				if engine != null:
					_apply_remote(type, action.get("data", {}) if action.get("data") is Dictionary else {}, od_id)
		await get_tree().process_frame
	_poll_busy = false


## 应用远端/服务端动作：pid 由动作发出者的 odID 推导（默认是对手，服务端代某人超时则可能是自己）。
func _apply_remote(type: String, data: Dictionary, from_odid: String = "", expected_turn_index: int = 0) -> void:
	if engine == null:
		return
	var actor_pid := _opp_pid
	if from_odid != "" and from_odid == Api.player_id:
		actor_pid = _my_pid
	match type:
		"start":
			pass                      # seed 已在建局时用过
		"begin":
			if engine.state.phase == Enums.PHASE_MULLIGAN:
				engine.start_battle()
		"play":
			engine.play_card(actor_pid, str(data.get("uid", "")), str(data.get("target", "")))
		"attack":
			engine.attack(actor_pid, str(data.get("attacker", "")), str(data.get("target", "")))
		"weapon":
			engine.weapon_attack(actor_pid)
		"power":
			engine.use_hero_power(actor_pid, str(data.get("target", "")))
		"end":
			if _online and expected_turn_index > 0:
				# 服务端权威回合收敛：联机 discover 先确定性结算，再把本地引擎推进到服务端 turnIndex。
				# 重复收到同一 turnIndex（如自己动作的回执/重连补发）不会多走回合；落后多少补齐多少。
				if engine.state.has_discover():
					engine.auto_resolve_discover()
				var guard_turn := 0
				while engine.state.turn_number < expected_turn_index and not engine.state.is_ended() and guard_turn < 32:
					guard_turn += 1
					var prev_turn: int = engine.state.turn_number
					engine.end_turn(str(engine.state.active_id))
					if engine.state.turn_number == prev_turn:
						break
			else:
				engine.end_turn(actor_pid)
		"concede":
			engine.end_turn(actor_pid)
		_:
			return
	_after_action()


## 客机等主机的 seed：WS 推送（毫秒级）与 HTTP 轮询双通道，谁先收到用谁；最多等 20 秒。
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
		await get_tree().create_timer(0.05).timeout
		waited += 0.05
		# WS 在线时 start 会直接走 _on_rt_action 设置 _remote_seed，HTTP 轮询只兜底 WS 未连上的情况
		if Rt.is_open():
			continue
		var actions: Array = await Api.poll_actions(_match_id, _seen_seq)
		for raw in actions:
			var seq := int(raw.get("seq", 0))
			if seq <= _seen_seq:
				continue
			var action: Dictionary = raw.get("action", {})
			if str(action.get("type", "")) == "start":
				_seen_seq = seq
				_remote_seed = int(action.get("data", {}).get("seed", 0))
				# 只消费 start 就停：同一批里的 begin 等动作留给建局后的正常重放，
				# 不在 seed 等待阶段提前吃掉。
				break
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
	_set_ai_phase(Locale.t("game.ai_starting", {}, "Opponent is thinking..."))
	await _wait_if_paused()
	var guard := 0
	while guard < 40 and engine.is_my_turn(_opp_pid) and not engine.state.is_ended():
		guard += 1
		_set_ai_phase(Locale.t("game.ai_playing", {}, "Opponent is playing..."))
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
	_collect_hand_anchors()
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
			var hit_pos := _fx_pos(tgt_uid)
			var atk_pos := _hero_fx_pos(who) if atk_uid == "weapon" else _fx_pos(atk_uid)
			_fx_later(0.0, func() -> void:
				if atk_uid == "weapon":
					# 英雄用武器攻击：没有卡面可冲刺，改为英雄条闪光 + 一道冲向目标的兵刃光迹
					_hero_attack_fx(who, tgt_uid)
				else:
					_attack_lunge(atk_uid, tgt_uid)
				_shake_uid(atk_uid)
				if tgt_uid != "hero":
					_shake_uid(tgt_uid, 4.0))
			_fx_later(0.1, func() -> void:
				if _fx_layer != null and hit_pos != Vector2.ZERO:
					# 命中帧：沿攻→守方向甩出一弯月牙刀光
					var dir := 0.0
					if atk_pos != Vector2.ZERO:
						dir = (hit_pos - atk_pos).angle()
					BattleVfx.slash(_fx_layer, _fx_local(hit_pos), dir, 220.0, Color(1.0, 0.93, 0.74, 0.92), 0.34)
				_impact(hit_pos, UI.CRIMSON, 15.0)
				_impact(hit_pos, Color(1, 0.88, 0.62, 0.9), 8.0)
				_sparks(hit_pos, Color(1.0, 0.82, 0.5, 0.95), 12)
				_screen_shake(3.0))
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
					_set_ai_phase(Locale.t("game.ai_attacking", {}, "Opponent is attacking..."))
				_log(Locale.t("game.log_ai_attack", {"attacker": atk_name}, ""))
		"play":
			Audio.play_sfx("play_card", 0.09)
			# 飞卡 + 落点爆发：随从落战场 / 法术中场爆开 / 武器落英雄条
			_play_card_fx(ev)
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
		"armor":
			var ar_pid := str(ev.get("player", ""))
			Audio.play_sfx("gold", 0.08)
			_pop_number(_hero_fx_pos(ar_pid), "+%d" % int(ev.get("amount", 0)), Color("#8fb8e8"))
			_fx_later(0.04, func() -> void:
				_impact(_hero_fx_pos(ar_pid), Color("#7fa6d9"), 22.0))
		"heal":
			var heal_pid := str(ev.get("player", ""))
			Audio.play_sfx("gold", 0.14)
			_fx_later(0.04, func() -> void:
				_impact(_hero_fx_pos(heal_pid), UI.OK_GREEN, 18.0))
			_pop_number(_hero_fx_pos(heal_pid),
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
			var wb_pid := str(ev.get("player", ""))
			_fx_later(0.04, func() -> void:
				var wp := _hero_fx_pos(wb_pid)
				_impact(wp, UI.GOLD_BRIGHT, 20.0)
				_sparks(wp, UI.GOLD, 10))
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
			var hp_pid := str(ev.get("player", ""))
			if hp_pid != _my_pid:
				# 我方手操在 _cast_power 已播；对手（AI/远端）的技能在这里补声
				Audio.play_sfx("power")
			_fx_later(0.0, func() -> void: _hero_power_fx(hp_pid))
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

## 换牌页的实时回执：已选几张、保留几张，按钮文案跟着变。
func _update_mulligan_ui(counter: Label, confirm: Button, picked: Array, total: int) -> void:
	var n := picked.size()
	if is_instance_valid(counter):
		counter.text = Locale.t("game.mulligan_counter", {"n": n, "keep": total - n},
				"Selected %d · Keeping %d" % [n, total - n])
	if is_instance_valid(confirm):
		confirm.text = Locale.t("game.mulligan_confirm", {}, "Confirm") if n == 0 \
				else Locale.t("game.mulligan_confirm_n", {"n": n},
						"Replace %d and redraw" % n)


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
	if _hand_scroll != null:
		_hand_scroll.visible = false
	overlay.add_title(Locale.t("game.mulligan", {}, "Choose cards to replace"))
	# 原来这一页只有标题和牌：点一张牌只是加个金边，没有任何文字说明，
	# 玩家不知道点了会发生什么、确认后又换掉了哪几张。补三样：说明、实时计数、结果回执。
	var me := engine.state.player(_my_pid)
	var hint := UI.label(Locale.t("game.mulligan_hint", {},
			"Tap a card to mark it for replacement. Leave all unselected to keep them."),
			UI.FS_SMALL, Color(UI.TEXT_DIM, 0.95), HORIZONTAL_ALIGNMENT_CENTER)
	hint.custom_minimum_size = Vector2(0, 22)
	overlay.body.add_child(hint)
	var counter := UI.label(Locale.t("game.mulligan_counter", {"n": 0, "keep": me.hand.size()},
			"Selected 0 · Keeping %d" % me.hand.size()), UI.FS_BODY, UI.GOLD,
			HORIZONTAL_ALIGNMENT_CENTER)
	overlay.body.add_child(counter)

	var row := UI.hbox(12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var picked: Array[String] = []
	# 按钮晚于卡牌创建，而 GDScript 的 lambda 是「按值捕获」局部变量：
	# 直接捕获 confirm 会永远拿到 null，点牌时按钮文案就不会变。
	# 用一个字典当容器（引用类型）承接，闭包里读 holder["confirm"] 才是那个真按钮。
	var holder := {"confirm": null}
	var confirm: Button = null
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
			var on := picked.has(uid)
			view.selected = on
			# 只是金边太弱、分不清「选中看详情」还是「标记要换掉」，
			# 再压暗一档：暗掉的就是会被换走的那张。压暗走 CardView.dimmed
			# 而不是 modulate —— modulate 会把金边一起压暗，选中反而看不出来。
			view.dimmed = on
			view.refresh()
			_update_mulligan_ui(counter, holder["confirm"], picked, me.hand.size()))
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

	confirm = UI.primary_button(Locale.t("game.mulligan_confirm", {}, "Confirm"))
	holder["confirm"] = confirm
	confirm.custom_minimum_size = Vector2(260, 48)
	confirm.pressed.connect(func() -> void:
		var n_pick := picked.size()
		var keep := me.hand.size() - n_pick
		engine.mulligan_replace(_my_pid, picked)
		engine.mulligan_replace(_opp_pid, [])
		engine.start_battle()
		overlay.queue_free()
		if _hand_scroll != null:
			_hand_scroll.visible = true
		_after_action()
		# 结果回执：确认之后原来什么都不显示，玩家不知道自己到底换了几张。
		var done := Locale.t("game.mulligan_done", {"n": n_pick, "keep": keep},
				"Mulligan done: replaced %d, kept %d" % [n_pick, keep])
		_log(done)
		_announce(done, UI.GOLD))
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
	# 结算先放一小段专属段落（victory/defeat，不循环），没有素材才退回短音效。
	if draw or not Audio.play_jingle("victory" if won else "defeat"):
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
	# 结算主视觉数值（从次要文案中拆出来，给大号数字+图标展示）
	var gold_delta: int = 0
	var elo_delta: int = 0
	# 本局真正发到收藏的那张卡（结算主视觉的奖励卡）
	var show_card := str(Meta.last_match_reward_card)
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
			gold_delta = int(res.get("gold", 0))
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
					gold_delta = _last_reward_gold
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
			elo_delta = int(Meta.history[0].get("change", 0)) if not Meta.history.is_empty() else 0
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
			# 联机把对手玩家 id 一并上报：否则服务端会把空 opponentId 写成 'AI'
			"opponentId": _opp_id if _online else "",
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

	# 结算页：直接构建带立绘、奖励卡、动态金光/余烬、图标与大号数字的结果视图
	_build_result_view(won, draw, reward_lines, show_card, gold_delta, elo_delta, my_hero_id)


## 结果视图（纯 UI，不写任何存档/账本）：victory 金辉放射 + 飘落金箔；
## defeat 暗红余烬。左英雄立绘 + 奖励卡 + 结构化奖励数字 + 操作按钮。
func _build_result_view(won: bool, draw: bool, reward_lines: Array[String],
		show_card: String, gold_delta: int, elo_delta: int, my_hero_id: String) -> void:
	var vp := get_viewport_rect().size
	var narrow_v := vp.x < 760.0
	var title_col := UI.GOLD_BRIGHT if won else (UI.TEXT if draw else UI.CRIMSON.lightened(0.12))
	var accent := title_col
	var res := Control.new()
	res.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	res.mouse_filter = Control.MOUSE_FILTER_STOP
	res.z_index = 60
	add_child(res)
	var dim := ColorRect.new()
	dim.color = Color(0.015, 0.022, 0.035, 0.90)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	res.add_child(dim)
	# 动态背景：胜利金色放射光 + 飘落金箔；失败暗红余烬
	var fx := _ResultParticles.new()
	fx.victory = won
	fx.tint = UI.GOLD_BRIGHT if won else (Color("#9aa3b2") if draw else Color("#e2664a"))
	res.add_child(fx)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	res.add_child(center)
	var panel := PanelContainer.new()
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.05, 0.065, 0.095, 0.95)
	psb.border_color = Color(accent, 0.62)
	psb.set_border_width_all(2)
	psb.set_corner_radius_all(18)
	psb.shadow_color = Color(0, 0, 0, 0.55)
	psb.shadow_size = 26
	psb.set_content_margin_all(22 if not narrow_v else 16)
	panel.add_theme_stylebox_override("panel", psb)
	panel.custom_minimum_size = Vector2(minf(720.0 if not narrow_v else 480.0, vp.x - 40.0), 0)
	center.add_child(panel)
	var root_v := UI.vbox(12)
	panel.add_child(root_v)

	# ── 标题徽记：圆形剑徽 + 大标题 + 副标题 ─────────────────
	var head := UI.hbox(14)
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	var emblem := _EmblemIcon.new()
	emblem.kind = "sword" if not draw else "rank"
	emblem.tint = accent
	emblem.custom_minimum_size = Vector2(58, 58)
	head.add_child(emblem)
	var title_box := UI.vbox(0)
	title_box.alignment = BoxContainer.ALIGNMENT_CENTER
	var title_text := Locale.t("game.draw_result", {}, "平局")
	if not draw:
		title_text = Locale.t("game.victory" if won else "game.defeat", {},
				"Victory" if won else "Defeat")
	var title := UI.title(title_text, UI.FS_H1, title_col)
	title_box.add_child(title)
	# 副标题：本地对局点名「对手「昵称」」；联机/无名时用通用的「对手」说法——永不出现 AI 字样
	var opp_word := Locale.t("game.opponent_word", {}, "对手")
	var has_nick := _opp_nick != "" and _opp_nick != opp_word
	var desc_text := ""
	if draw:
		desc_text = Locale.t("game.draw_vs", {"name": _opp_nick}, "与对手「%s」战成平局" % _opp_nick) if has_nick \
				else Locale.t("game.draw_result", {}, "平局")
	elif won:
		desc_text = Locale.t("game.victory_vs", {"name": _opp_nick}, "你击败了对手「%s」" % _opp_nick) if has_nick \
				else Locale.t("game.victory_desc", {}, "恭喜你击败了对手！")
	else:
		desc_text = Locale.t("game.defeat_vs", {"name": _opp_nick}, "惜败于对手「%s」" % _opp_nick) if has_nick \
				else Locale.t("game.defeat_desc", {}, "对手击败了你")
	var hero_name := Locale.hero_name(me_hero_for_result(my_hero_id)) if my_hero_id != "" else ""
	if hero_name != "":
		desc_text = "%s · %s" % [hero_name, desc_text]
	title_box.add_child(UI.label(desc_text, UI.FS_SMALL, UI.TEXT_DIM))
	head.add_child(title_box)
	root_v.add_child(head)
	var sep := ColorRect.new()
	sep.color = Color(accent, 0.28)
	sep.custom_minimum_size = Vector2(0, 1)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_v.add_child(sep)

	# ── 主体：英雄立绘 + 奖励卡 + 奖励数字 ──────────────────
	var body := UI.hbox(18 if not narrow_v else 10)
	body.alignment = BoxContainer.ALIGNMENT_CENTER
	var body_hero_wrap: Control = null
	var body_card_wrap: Control = null
	var hero_tex := Database.hero_texture(my_hero_id) if my_hero_id != "" else null
	var card_tpl: CardData = Database.template(show_card) if show_card != "" else null
	if narrow_v:
		# 竖屏：立绘收小与奖励信息并排；奖励卡单独一行居中
		root_v.add_child(body)
	else:
		root_v.add_child(body)
	if hero_tex != null:
		var hs := Vector2(84, 126) if narrow_v else Vector2(104, 156)
		body_hero_wrap = _result_portrait(hero_tex, hs, accent)
		body.add_child(body_hero_wrap)
	if card_tpl != null and not narrow_v:
		body_card_wrap = _result_card_block(card_tpl, Vector2(118, 167))
		body.add_child(body_card_wrap)

	var info := UI.vbox(8)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	info.custom_minimum_size = Vector2(180 if narrow_v else 230, 0)
	var gold_lbl: Label = null
	if gold_delta > 0:
		var g_row := UI.hbox(8)
		g_row.alignment = BoxContainer.ALIGNMENT_CENTER
		var g_ic := _EmblemIcon.new()
		g_ic.kind = "gift"
		g_ic.tint = UI.GOLD_BRIGHT
		g_ic.custom_minimum_size = Vector2(34, 34)
		g_row.add_child(g_ic)
		gold_lbl = UI.title("+0", UI.FS_H2, UI.GOLD_BRIGHT)
		g_row.add_child(gold_lbl)
		var g_unit := UI.label(Locale.t("common.gold", {}, "Gold"), UI.FS_SMALL, UI.TEXT)
		g_unit.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		g_row.add_child(g_unit)
		info.add_child(g_row)
	if elo_delta != 0:
		var e_col := UI.OK_GREEN if elo_delta > 0 else UI.CRIMSON
		var e_row := UI.hbox(8)
		e_row.alignment = BoxContainer.ALIGNMENT_CENTER
		var e_ic := _EmblemIcon.new()
		e_ic.kind = "rank"
		e_ic.tint = e_col
		e_ic.custom_minimum_size = Vector2(30, 30)
		e_row.add_child(e_ic)
		var e_lbl := UI.label("%s %+d" % [Locale.t("leaderboard.rank", {}, "ELO"), elo_delta],
				UI.FS_BODY, e_col)
		e_row.add_child(e_lbl)
		info.add_child(e_row)
	var card_added_text := Locale.t("game.reward_card_added", {}, "1 card added to your collection")
	var secondary := 0
	for line in reward_lines:
		if show_card != "" and line == card_added_text:
			continue   # 卡已在前景展示，不再重复一行小字
		if line.begins_with("+ ") or line.begins_with("★"):
			continue   # 额外卡牌/勋章名放在按钮区上方的说明行（下面补）
		info.add_child(UI.multiline_label(line, UI.FS_SMALL, UI.TEXT_DIM))
		secondary += 1
	if narrow_v and card_tpl != null:
		body_card_wrap = _result_card_block(card_tpl, Vector2(96, 136))
		var ccenter := CenterContainer.new()
		ccenter.add_child(body_card_wrap)
		root_v.add_child(ccenter)
	body.add_child(info)
	# 额外卡牌 / 勋章文字：有则列在奖励卡旁边的小字
	for line in reward_lines:
		if line.begins_with("+ ") or line.begins_with("★"):
			var extra := UI.label(line, UI.FS_SMALL, UI.GOLD)
			extra.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			root_v.add_child(extra)

	# ── 操作按钮 ────────────────────────────────────────────
	var row := UI.hbox(12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var rematch := UI.primary_button(Locale.t("game.btn_rematch", {}, "Rematch"))
	rematch.custom_minimum_size = Vector2(190 if not narrow_v else 0, UI.touch_min_h(50))
	rematch.size_flags_horizontal = Control.SIZE_EXPAND_FILL if narrow_v else Control.SIZE_SHRINK_CENTER
	rematch.pressed.connect(func() -> void:
		await AdService.show_result_interstitial()
		if not is_inside_tree():
			return
		if _training_id != "":
			Router.go("training")
		elif _mission_id == "":
			Router.go("battle", Router.payload)
		else:
			Router.go("adventure"))
	row.add_child(rematch)
	var back := UI.accent_button(Locale.t("game.btn_return", {}, "Return to Menu"), "jade", UI.FS_BODY)
	back.custom_minimum_size = Vector2(190 if not narrow_v else 0, UI.touch_min_h(46))
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL if narrow_v else Control.SIZE_SHRINK_CENTER
	back.pressed.connect(func() -> void:
		await AdService.show_result_interstitial()
		if not is_inside_tree():
			return
		Router.go("adventure" if _run_mode else "menu"))
	row.add_child(back)
	root_v.add_child(row)

	# 源端结算页的「看广告双倍奖励」：只有普通对局、且赢了才出现。
	# 不能出广告的平台不再摆一个点了只会失败的按钮：
	#   · Android / iOS 原生：AdMob 激励视频
	#   · 桌面 DEBUG + DSH_AD_TEST=1：明确标注的「测试广告」预览（macOS 没有 AdMob SDK）
	if won and _mission_id == "" and _training_id == "" and AdService.can_reward():
		var double_btn := UI.button(Locale.t("game.ad_double_reward", {}, "Double rewards (ad)"),
				UI.FS_SMALL)
		double_btn.custom_minimum_size = Vector2(240, 38)
		double_btn.pressed.connect(func() -> void: await _claim_double_reward(res, double_btn))
		var wrap2 := UI.hbox(8)
		wrap2.alignment = BoxContainer.ALIGNMENT_CENTER
		wrap2.add_child(UI.label("×2", UI.FS_BODY, UI.GOLD))
		wrap2.add_child(double_btn)
		root_v.add_child(wrap2)

	# 入场动画（尊重动效开关）并触发金币计数音效
	_play_result_intro.call_deferred(panel, title, body_hero_wrap, body_card_wrap, gold_lbl, gold_delta)


## 结算页英雄立绘：圆角描边 + 四角包金
func _result_portrait(tex: Texture2D, sz: Vector2, tint: Color) -> Control:
	var wrap := Control.new()
	wrap.custom_minimum_size = sz
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var frame := PanelContainer.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.add_theme_stylebox_override("panel", UI.stylebox(Color(tint, 0.10), UI.R_MD, Color(tint, 0.85), 2, 3))
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tr := TextureRect.new()
	tr.texture = tex
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tr.custom_minimum_size = sz - Vector2(6, 6)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not is_instance_valid(tr):
		return wrap
	frame.add_child(tr)
	wrap.add_child(frame)
	var halo := UI.FrameCorners.new()
	halo.tint = tint
	halo.arm = 14.0
	halo.width = 2.0
	wrap.add_child(halo)
	return wrap


## 结算页奖励卡：卡面 + 稀有度光角 + 卡名
func _result_card_block(tpl: CardData, sz: Vector2) -> Control:
	var block := UI.vbox(4)
	block.alignment = BoxContainer.ALIGNMENT_CENTER
	block.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cv := CardView.new()
	cv.setup(tpl, "small", false)
	cv.resize_to(sz)
	var rarity_col := Enums.rarity_color(tpl.rarity)
	var halo := UI.FrameCorners.new()
	halo.tint = rarity_col
	halo.arm = 16.0
	halo.width = 2.4
	cv.add_child(halo)
	block.add_child(cv)
	var nm := UI.label(Locale.card_name(tpl), UI.FS_SMALL, UI.GOLD)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	block.add_child(nm)
	return block


func me_hero_for_result(hero_id: String) -> HeroData:
	return Database.hero(hero_id)


func _play_result_intro(panel: Control, title: Control, hero_wrap: Control, card_wrap: Control,
		gold_lbl: Label, gold_delta: int) -> void:
	if not is_instance_valid(panel):
		return
	var motion := UI.motion_enabled()
	panel.modulate.a = 1.0 if not motion else 0.0
	if motion:
		var tw := create_tween()
		tw.tween_property(panel, "modulate:a", 1.0, 0.28)
	if is_instance_valid(title) and motion:
		title.pivot_offset = title.size * 0.5
		title.scale = Vector2(1.4, 1.4)
		var tt := create_tween()
		tt.tween_interval(0.06)
		tt.tween_property(title, "scale", Vector2.ONE, 0.42).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if is_instance_valid(hero_wrap) and motion:
		hero_wrap.modulate.a = 0.0
		var ht := create_tween()
		ht.tween_interval(0.12)
		ht.tween_property(hero_wrap, "modulate:a", 1.0, 0.32)
	if is_instance_valid(card_wrap) and motion:
		card_wrap.pivot_offset = card_wrap.size * 0.5
		card_wrap.scale = Vector2(0.6, 0.6)
		card_wrap.modulate.a = 0.0
		var ct := create_tween()
		ct.tween_interval(0.18)
		ct.set_parallel(true)
		ct.tween_property(card_wrap, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		ct.tween_property(card_wrap, "modulate:a", 1.0, 0.28)
	if gold_delta > 0 and is_instance_valid(gold_lbl):
		if motion:
			_count_up_gold(gold_lbl, gold_delta)
		else:
			gold_lbl.text = "+%d" % gold_delta


func _count_up_gold(lbl: Label, amount: int) -> void:
	var tw := create_tween()
	tw.tween_interval(0.32)
	tw.tween_method(func(v: float) -> void:
		if is_instance_valid(lbl):
			lbl.text = "+%d" % int(round(v)), 0.0, float(amount), 0.60)
	tw.tween_callback(func() -> void:
		if is_instance_valid(lbl):
			lbl.text = "+%d" % amount)
	tw.tween_callback(func() -> void: Audio.play_sfx("gold", 0.05))
	tw.parallel().tween_property(lbl, "scale", Vector2(1.18, 1.18), 0.10)
	tw.tween_property(lbl, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## 源端 `_claimDoubleReward`：先播完激励视频才发；发的是
## 「再给一份金币 + 同稀有度随机一张随从卡」，不是把分数翻倍。
## 【C-07/PR-02 修复】失败不再永久锁死：只在广告播放期间置灰，
## 失败恢复可点、文案回到「重试」；成功才写「已翻倍」。
## 【RK-01/F2】金币与卡牌不再本地发放，进待入账队列由服务端账本入账。
func _claim_double_reward(_overlay: Node, btn: Button) -> void:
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


## 结算页徽记：圆底描金环 + 矢量图标（剑=胜负 / 礼物=金币 / 段位=ELO）
class _EmblemIcon extends Control:
	var kind := "sword"
	var tint: Color = Color("#f0d49a")

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5
		draw_circle(c, r, Color(tint.r, tint.g, tint.b, 0.14))
		draw_arc(c, r - 1.5, 0.0, TAU, 40, Color(tint, 0.95), 2.4, true)
		draw_arc(c, r - 6.0, 0.0, TAU, 40, Color(tint, 0.45), 1.2, true)
		var box := r * 1.05
		SilkIcon.draw(self, kind, Rect2(c - Vector2(box, box) * 0.5, Vector2(box, box)), tint)


## 结算页动态背景：胜利金色放射光 + 飘落金箔；失败/平局暗色余烬缓慢上浮
class _ResultParticles extends Control:
	var victory := true
	var tint: Color = Color("#f0d49a")
	var _dots: Array = []
	var _t := 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		for i in 56:
			_dots.append({
				"x": randf(), "y": randf_range(-0.15, 1.0), "spd": randf_range(0.045, 0.15),
				"r": randf_range(1.6, 4.4), "ph": randf_range(0.0, TAU), "sw": randf_range(0.5, 1.8),
				"a": randf_range(0.22, 0.75), "rot": randf_range(0.0, TAU), "vr": randf_range(-2.2, 2.2),
			})
		if not UI.motion_enabled():
			set_process(false)

	func _process(delta: float) -> void:
		_t += delta
		for d in _dots:
			if victory:
				d.y += float(d.spd) * delta
				if d.y > 1.08:
					d.y = -0.08
					d.x = randf()
			else:
				d.y -= float(d.spd) * 0.55 * delta
				if d.y < -0.08:
					d.y = 1.08
					d.x = randf()
			d.x += sin(_t * float(d.sw) + float(d.ph)) * 0.015 * delta
			d.rot += float(d.vr) * delta
		queue_redraw()

	func _draw() -> void:
		var vp := size
		if victory:
			var c := Vector2(vp.x * 0.5, minf(vp.y * 0.44, 330.0))
			var reach := maxf(vp.x, vp.y) * 0.75
			for i in 18:
				var ang := -PI * 0.5 + (float(i) - 8.5) * 0.15 + sin(_t * 0.5 + float(i)) * 0.03
				var p1 := c + Vector2(cos(ang), sin(ang)) * 72.0
				var p2 := c + Vector2(cos(ang - 0.05), sin(ang - 0.05)) * reach
				var p3 := c + Vector2(cos(ang + 0.05), sin(ang + 0.05)) * reach
				draw_polygon(PackedVector2Array([p1, p2, p3]), PackedColorArray([
					Color(tint.r, tint.g, tint.b, 0.10), Color(tint.r, tint.g, tint.b, 0.0),
					Color(tint.r, tint.g, tint.b, 0.0)]))
		for d in _dots:
			var p := Vector2(float(d.x) * vp.x, float(d.y) * vp.y)
			var col := Color(tint.r, tint.g, tint.b,
					float(d.a) * (0.6 + 0.4 * sin(_t * 2.0 + float(d.ph))))
			if victory:
				var r := float(d.r)
				var ca := cos(float(d.rot))
				var sa := sin(float(d.rot))
				draw_colored_polygon(PackedVector2Array([
					p + Vector2(ca, sa) * r * 1.7, p + Vector2(-sa, ca) * r,
					p - Vector2(ca, sa) * r * 1.7, p + Vector2(sa, -ca) * r]), col)
			else:
				draw_circle(p, float(d.r) * 0.8, col)


## 模态遮罩：暗底 + 居中竖排内容
## 英雄技能钮的圆盘底座：按控件短边自绘正圆，
## 不依赖 StyleBoxFlat 的圆角——按钮被布局挤成 35×50 时，圆角只能画出一个椭圆。
class PowerDisc extends Control:
	var tint: Color = Color("#241b11")

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		resized.connect(queue_redraw)

	func _draw() -> void:
		var r := minf(size.x, size.y) * 0.5 - 1.0
		if r <= 2.0:
			return
		var c := size * 0.5
		draw_circle(c + Vector2(0, 2), r + 0.5, Color(0, 0, 0, 0.45))
		draw_circle(c, r, Color("#140f09"))
		draw_circle(c, r - 1.4, tint)
		draw_circle(c - Vector2(0, r * 0.2), r * 0.78, Color(1, 0.93, 0.78, 0.05))
		draw_arc(c, r - 1.8, 0.0, TAU, 48, Color(UI.GOLD, 0.78), 1.6, true)
		draw_arc(c, r - 3.4, PI * 1.06, PI * 1.94, 20, Color(1, 0.95, 0.82, 0.45), 1.4, true)


class Overlay extends Control:

	var body: VBoxContainer

	func _init() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_STOP
		# 手牌为了斗地主式叠放给每张牌设了 z_index = 张序（1..n），
		# overlay 默认 z=0 会被牌盖住——「换牌时卡牌挡住后面的按钮」就是这么来的。
		z_index = 60
		var dim := ColorRect.new()
		# 0.93 会把整个牌桌压成一片黑，换牌时看不见自家/对手英雄和回合信息，
		# 像页面没加载完。压到 0.74：弹层立起来，战场仍然读得出来。
		dim.color = Color(0.03, 0.03, 0.04, 0.80)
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
