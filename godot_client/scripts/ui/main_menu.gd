## 主菜单：英雄台 + 主行动 + 系统入口。
##
## 信息架构（用户 2026-12-27 定）：首页只放「进场要用的东西」——
##   左上：我（头像 / 名字 / 段位）与金币钻石，点进账户页
##   右上：公告铃 / 签到 / 设置 / 更多（更多里有退出）
##   中央：2–3 个透明底立绘，中间是当前主将，点任意人像进选将
##   右下：开始对战 / 在线 PK 两个大按钮，下面一排小图标次级入口
## 场次胜率归成就页、战令归商店、卡组归卡牌库，首页不再重复一遍。
extends ScreenBase

## 行动列宽：只装两个大按钮与一排小图标，不需要更宽
const SIDE_W := 300
const GRID_ROW := 44

var _hero: HeroData = null
## 英雄台上的人像：[{node, holder, main, hero}]，供尺寸反算与测试核对
var _figures: Array = []
var _stage_row: HBoxContainer = null
## 英雄台轮播：全员环形表 + 当前 C 位索引（C 位就是当前主将）
var _roster: Array = []
var _slot: int = 0
var _stage_narrow: bool = false
## 舞台根节点：窄屏时它的高度是算出来的定值，否则人物会溢出到按钮上
var _stage_host: Control = null
var _rotating: bool = false
## 英雄台自己走：每 6 秒把下一位请上 C 位，手动滑动/点击后重新计时。
const AUTO_ADVANCE_SECS := 6.0
var _auto_timer: Timer = null
var _news_icon: Button = null
var _checkin_icon: Button = null
var _news_more: LinkButton = null
var _news_label: Label = null
var _announce_bar: PanelContainer = null
var _news_items: Array = []
var _news_index: int = 0
var _news_timer: Timer = null
var _gold_label: Label = null
var _gems_label: Label = null


## 真机自检开关：iOS 启动后自动截 5 屏到 Documents/shots/。
## 默认关闭 —— 巡览会自己切屏，手动测 iOS 时会把正在看的页面带走。
const SHOT_ON_BOOT := false


func portrait_base() -> bool:
	return true


## 源端 home_screen.dart:274 有 AdBannerSlot。
func _init() -> void:
	wants_banner = true


## 首启欢迎卡：源端在 home_screen 的 _init 里读 SharedPreferences 的 tutorial_done，
## 未完成就叠一层 TutorialOverlay。这里用 Meta.tutorial_done 等价实现。
func _ready() -> void:
	Audio.play_music("menu")
	# 主菜单专属 MediaForge 水墨横幅主视觉（其他屏仍用战场背景）
	for c in get_children():
		if c is Backdrop:
			(c as Backdrop).set_menu_art()
			break
	# 菜单已就绪，空闲期把英雄/卡牌立绘分帧预热。
	# 不预热的话，第一次进选将页要同步解 ~21 张 webp（实测冷 497ms），
	# 玩家点「对战」后会看到近半秒空窗。
	Database.warm_textures_async()
	super._ready()
	Analytics.track("home_ready", {
		"boot_ms": Analytics.boot_ms(),
		"is_guest": not Api.has_account(),
	})
	# F10 / SEC-12：首启数据上报同意弹窗。三态默认「未询问」；
	# 拒绝仍可完整离线游玩，不阻断首局（可稍后再说，下次进首页再问）。
	if not SaveData.consent_asked():
		_ask_consent.call_deferred()
	TutorialOverlay.maybe_show(self)
	# 版本更新提醒：拉服务端最新版本，比本地新就弹一次（断网静默）
	UpdateCheck.maybe_prompt(self)


## 首启同意弹窗：允许 / 拒绝 / 稍后再说。不预勾、可撤回（设置页可改）。
func _ask_consent() -> void:
	if not is_inside_tree() or SaveData.consent_asked():
		return
	var layer := _overlay(118, 480.0)
	# 稍后再说 = 本次不决定：这个弹窗允许通过点空白处关闭（_overlay 自带），
	# 下次进首页仍会再问；「允许/拒绝」才是正式决定。
	var box: VBoxContainer = layer.get_meta("box")
	box.add_child(UI.title(Locale.t("consent.title", {}, "Usage data"),
			UI.FS_H3, UI.GOLD))
	var body := UI.label(Locale.t("consent.body", {},
			"Anonymous play events help us improve the game. Decline keeps everything offline."),
			UI.FS_SMALL, UI.TEXT_DIM)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(430, 0)
	box.add_child(body)
	var row := UI.hbox(10)
	row.alignment = BoxContainer.ALIGNMENT_END
	var later := UI.ghost_button(Locale.t("consent.later", {}, "Later"))
	later.pressed.connect(func() -> void: layer.queue_free())
	row.add_child(later)
	var decline := UI.ghost_button(Locale.t("consent.decline", {}, "Decline"), UI.FS_BODY)
	decline.pressed.connect(func() -> void:
		layer.queue_free()
		Analytics.set_consent(false))
	row.add_child(decline)
	var allow := UI.primary_button(Locale.t("consent.allow", {}, "Allow"))
	allow.pressed.connect(func() -> void:
		layer.queue_free()
		Analytics.set_consent(true))
	row.add_child(allow)
	box.add_child(row)
	# Xsolla Login widget 授权完会带着 ?token= 跳回站根（Godot 没有 /auth/xsolla 这种子路由），
	# 所以首页也要认这个参数，兑换成功后清掉地址栏再刷新一次
	if AppConfig.is_web:
		var cb_token := Api.web_query_param("token")
		if cb_token != "":
			_handle_xsolla_return(cb_token)
			return
	# 源端 AuthProvider.loadSession：本地无会话时尝试 Xsolla 静默登录（仅 Web 有效）
	if AppConfig.is_web and not Api.has_account():
		_silent_xsolla()
	# 真机自检：Debug 包启动后把首屏存进 Documents/shots/，方便用 devicectl 拉回来核对
	if OS.has_feature("ios") and SHOT_ON_BOOT:
		# 真机自检：每次启动都跑一遍 5 屏巡览，把画面与控件尺寸写进 Documents/shots/，
		# 方便 pc 端用 devicectl 拉回来逐屏核对。发布前把 SHOT_ON_BOOT 改成 false。
		await get_tree().process_frame
		await get_tree().process_frame
		Layout.dump_ui()
		Layout.capture_tour(["menu", "menu!more", "collection", "shop", "account", "settings"])


## Xsolla 回调：拿 ?token= 换本站会话，成功就重进首页让货币与昵称刷新
func _handle_xsolla_return(tok: String) -> void:
	Api.web_redirect(Api.web_page_url())
	var res: Dictionary = await Api.xsolla_login(tok)
	if not bool(res.get("ok", false)):
		toast(Locale.t("auth.xsolla_login_failed", {}, "Xsolla sign-in failed"))
		return
	Router.go("menu")


## 静默登录成功后刷新一次首页货币/名字（失败静默，不打扰玩家）
func _silent_xsolla() -> void:
	var ok: bool = await Api.try_silent_xsolla()
	if ok:
		Router.go("menu")


func _build() -> void:
	var vp := get_viewport_rect().size
	var narrow := vp.x < 1120
	_hero = Database.hero(SaveData.last_hero())
	if _hero == null:
		var all := Database.all_heroes()
		_hero = all[0] if not all.is_empty() else null
	# 轮播环形表：把全员按库序排好，索引对上当前主将；左右切换就是在表上走一位
	_roster = Database.all_heroes()
	_slot = 0
	for i in _roster.size():
		if _hero != null and _roster[i].id == _hero.id:
			_slot = i

	content.add_theme_constant_override("separation", 10)
	content.add_child(_header(narrow))
	if narrow:
		content.add_child(_narrow_body())
	else:
		content.add_child(_wide_body())
	_load_news()
	# 换周后第一次进主页弹一次「本周试用卡牌」（源端 _checkWeeklyTrial）。
	# 延后一帧：等本帧布局完成再叠弹窗，否则居中面板会按 0 尺寸居中
	_check_weekly_trial.call_deferred()


func _wide_body() -> Control:
	# 左：英雄台吃满剩余宽度；右：一条窄行动列。不做两栏等高板面。
	var body := UI.hbox(18)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(_hero_stage(false))
	body.add_child(_action_panel(false))
	return body


func _narrow_body() -> Control:
	# 竖屏也不套滚动容器：人像要吃掉剩余高度，滚动容器只会把它压到最小尺寸，
	# 底下留出一大片空白（用户看到的「中间空一块」）。
	var col := UI.vbox(12)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# 人像块高度是算出来的定值，剩下的高度在「人物之上」与「人物之下」两次分配，
	# 人物就落在画面中部偏上，既不顶天，也把底部留给主按钮。
	var top_gap := Control.new()
	top_gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	top_gap.size_flags_stretch_ratio = 1.0
	top_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(top_gap)
	col.add_child(_hero_stage(true))
	var bottom_gap := Control.new()
	bottom_gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bottom_gap.size_flags_stretch_ratio = 0.8
	bottom_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(bottom_gap)
	col.add_child(_action_panel(true))
	return col


# ── 顶栏 ───────────────────────────────────────────────────
## 左上是我：头像 / 名字 / 段位 + 金币钻石（用户级信息都收在这一簇，点进账户页）。
## 右上全是系统入口：公告铃 / 签到礼盒 / 设置齿轮 / 更多。

func _header(narrow: bool) -> Control:
	if narrow:
		return _header_narrow()
	var head := UI.hbox(10)
	head.custom_minimum_size = Vector2(0, 56)
	head.add_child(_player_chip())
	head.add_child(_currency_bar())
	head.add_child(_stretch())
	head.add_child(_news_btn())
	head.add_child(_checkin_btn())
	head.add_child(_settings_btn())
	head.add_child(_more_btn())
	return head


func _header_narrow() -> Control:
	var head := UI.vbox(6)
	var r1 := UI.hbox(8)
	r1.add_child(_player_chip())
	r1.add_child(_stretch())
	r1.add_child(_settings_btn())
	r1.add_child(_more_btn())
	head.add_child(r1)
	var r2 := UI.hbox(8)
	r2.add_child(_currency_bar())
	r2.add_child(_stretch())
	r2.add_child(_news_btn())
	r2.add_child(_checkin_btn())
	head.add_child(r2)
	return head


## 玩家簇：圆头像 + 名字 + 段位小字，点一下进账户页看详情（不在这里堆统计）。
func _player_chip() -> Control:
	# 根部必须是按内容算宽的容器：外层用绝对定位的话，父 HBox 只会给它 0 宽，
	# 名字和右边的货币会叠在一起。
	var row := UI.hbox(10)
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var signed_in := Api.has_account() and Api.player_name != ""
	var shown := Api.player_name if signed_in else Locale.t("auth.login", {}, "Login")
	row.add_child(_avatar_disc(shown.substr(0, 1).to_upper(), 46))

	var col := UI.vbox(0)
	col.add_theme_constant_override("separation", 0)
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var name_l := UI.label(shown, UI.FS_BODY, UI.TEXT if signed_in else UI.GOLD_BRIGHT)
	name_l.clip_text = true
	name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(name_l)
	var sub := UI.label(_rank_text() if signed_in else Locale.t("home.guest_hint", {}, "Guest mode"),
			UI.FS_TINY, UI.TEXT_DIM)
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(sub)
	row.add_child(col)

	_make_clickable(row, func() -> void: Router.go("account", {"mode": "login"}))
	return row


func _avatar_disc(text: String, px: int = 36) -> Control:
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(px, px)
	holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var disc := PanelContainer.new()
	disc.add_theme_stylebox_override("panel",
			UI.stylebox(Color(UI.GOLD, 0.14), int(px * 0.5), Color(UI.GOLD, 0.5), 1, 0))
	disc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	disc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := UI.label(text, UI.FS_SMALL, UI.GOLD_BRIGHT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	disc.add_child(l)
	holder.add_child(disc)
	return holder


## 设置只留齿轮：文字按钮和玩家名挤在一起，看起来像两个输入框
func _settings_btn() -> Button:
	var b := UI.icon_button("settings", 26, Locale.t("general.settings", {}, "Settings"), 54)
	b.pressed.connect(func() -> void: Router.go("settings"))
	return b

func _status_line() -> Control:
	# 离线不画：首页只需要「在线」这一个正向信号，故障细节归设置页
	if not Api.online:
		return null
	var row := UI.hbox(6)
	var dot := UI.label("●" if Api.online else "○", UI.FS_TINY,
			UI.OK_GREEN if Api.online else UI.TEXT_DIM)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UI.set_tip(dot, ("online · %d ms" % Api.ping_ms) if Api.online else "offline")
	row.add_child(dot)
	return row


## 底部系统公告条（对齐源端 AnnouncementBar：独立一条，有则显示、无则整条隐藏）
## 公告与签到都收成小图标：首页不再有一条占满宽度的通告带。
func _news_btn() -> Button:
	var b := UI.icon_button("bell", 26, Locale.t("home.announce", {}, "News"), 54)
	_news_icon = b
	b.pressed.connect(_show_news)
	return b


func _checkin_btn() -> Button:
	var b := UI.icon_button("gift", 26, Locale.t("home.btn_checkin", {}, "Check in"), 54)
	_checkin_icon = b
	b.pressed.connect(func() -> void: _do_checkin(b))
	return b

func _currency_bar() -> Control:
	# 货币不再是字体符号（◆ / ❖ 与全站的矢量线稿图标不是一套语言）：
	# 每种货币 = 一个 26px 线稿图标 + 紧随的数字，图标与数字同一基线。
	var row := UI.hbox(18)
	_gold_label = UI.label("")
	_gems_label = UI.label("")
	for entry in [[_gold_label, "coin", UI.GOLD], [_gems_label, "gem", UI.JADE]]:
		var l: Label = entry[0]
		l.add_theme_font_size_override("font_size", UI.FS_H3)
		l.add_theme_color_override("font_color", entry[2])
		l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
		l.add_theme_constant_override("shadow_offset_x", 1)
		l.add_theme_constant_override("shadow_offset_y", 1)
		l.custom_minimum_size = Vector2(60, 0)
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(_currency_item(str(entry[1]), entry[2], l))
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_paint_currency(Meta.gold, Meta.gems, Meta.dust)
	Meta.currency_changed.connect(_paint_currency)
	return row


## 一枚货币：26px 线稿图标（金币 = 圆钱方孔，钻石 = 切面菱形）+ 数字。
func _currency_item(kind: String, color: Color, label: Label) -> Control:
	var row := UI.hbox(7)
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var box := Control.new()
	box.custom_minimum_size = Vector2(26, 26)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var g := UI.IconGlyph.new()
	g.kind = kind
	g.glyph_px = 26
	g.color = color
	box.add_child(g)
	row.add_child(box)
	row.add_child(label)
	return row


func _paint_currency(g: int, m: int, d: int) -> void:
	if _gold_label == null:
		return
	_gold_label.text = str(g)
	_gems_label.text = str(m)


# ── 主将 ───────────────────────────────────────────────────

# ── 英雄台 ──────────────────────────────────────────────────
## 主页只放「人」：2–3 个透明底立绘立在战场画面上，中间那位是当前主将。
## 段位、场次、战令这些用户级信息不放在首页——它们分别归账户页、成就页、商店。

func _hero_stage(narrow: bool = false) -> Control:
	# 用裸 Control 而不是容器：左右切换箭头要按锚点自由贴在两侧，
	# PanelContainer 会把每个子节点强行铺满。
	var p := Control.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_vertical = Control.SIZE_EXPAND_FILL if not narrow else Control.SIZE_SHRINK_END
	p.mouse_filter = Control.MOUSE_FILTER_PASS
	p.clip_contents = false
	_stage_narrow = narrow
	_stage_host = p
	# 地光：底沿一团很淡的暖光。人物原画偏暗，直接立在暗背景上会糊成剪影；
	# 一层 16% 的暖色径向光既不改变背景画面，又能把人从背景里托出来。
	var glow := ColorRect.new()
	glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.material = _stage_glow_material()
	p.add_child(glow)
	var col := UI.vbox(0)
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(col)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 6)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(row)
	# 人像脚底与名字都贴在舞台底线上，再留 22px 天头，否则最后一行的副标题
	# 会被视口下沿吃掉（实测 1280×720 下「兵家 · 卫」正好被切一半）。
	col.add_child(UI.vspace(22))
	_stage_row = row

	# 轮播不摆箭头：舞台上整块接管左右滑动，箭头会跟立绘抢视线，手机上也点不准。
	# 空白处的甩动交给舞台本体，人物块自己拦下事件（下面的 _hero_figure）。
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	_bind_swipe(p, Callable())

	_rebuild_figures(false)

	_auto_timer = Timer.new()
	_auto_timer.wait_time = AUTO_ADVANCE_SECS
	# autostart 而不是立刻 start()：这时候舞台还没进树，start() 会报
	# "Unable to start the timer because it's not inside the scene tree"。
	_auto_timer.autostart = true
	_auto_timer.timeout.connect(_auto_advance)
	p.add_child(_auto_timer)

	if narrow:
		_apply_stage_size(true)
		if not get_viewport().size_changed.is_connected(_fit_stage_narrow):
			get_viewport().size_changed.connect(_fit_stage_narrow)
	else:
		_apply_stage_size(false)
		if not get_viewport().size_changed.is_connected(_fit_stage):
			get_viewport().size_changed.connect(_fit_stage)
	return p


## 水平甩过 60px = 翻页；否则轻点交给 on_tap（传空 Callable 就是不处理）。
## 用一次按下-抬起的水平位移判断，比另挂 Drag 手势稳，也不会跟点击抢事件。
func _bind_swipe(node: Control, on_tap: Callable) -> void:
	var press_x := -1.0
	node.gui_input.connect(func(ev: InputEvent) -> void:
		if not (ev is InputEventMouseButton) or ev.button_index != MOUSE_BUTTON_LEFT:
			return
		if ev.pressed:
			press_x = ev.position.x
			return
		if press_x < 0.0:
			return
		var dx: float = ev.position.x - press_x
		press_x = -1.0
		if absf(dx) >= 60.0:
			_rotate(-1 if dx > 0.0 else 1)
		elif on_tap.is_valid():
			on_tap.call())


## 自动换人：正在入场动画里就等下一拍，只有一位英雄不转。
func _auto_advance() -> void:
	if _rotating or _roster.size() < 2 or not is_visible_in_tree():
		return
	_rotate(1, false)


## 手动交互后重新开始计时，免得刚滑过去两秒就被自动换走。
func _restart_auto() -> void:
	if _auto_timer != null and _auto_timer.is_inside_tree():
		_auto_timer.start()


## 换人时的入场：三人依次淡入，新 C 位额外从 0.93 放大到原尺寸。
func _play_stage_intro() -> void:
	if _figures.is_empty():
		return
	_rotating = true
	var i := 0
	for f in _figures:
		var node: Control = f["node"]
		node.modulate.a = 0.0
		var tw := create_tween()
		tw.tween_interval(0.04 * float(i))
		tw.tween_property(node, "modulate:a", 1.0, 0.20)
		if bool(f["main"]):
			var tw2 := create_tween()
			tw2.tween_interval(0.04)
			tw2.tween_callback(func() -> void:
				node.pivot_offset = Vector2(node.size.x * 0.5, node.size.y)
				node.scale = Vector2(0.93, 0.93))
			tw2.tween_property(node, "scale", Vector2.ONE, 0.26) \
					.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		i += 1
	var guard := create_tween()
	guard.tween_interval(0.45)
	guard.tween_callback(func() -> void: _rotating = false)


## 台上站谁：环形表上以 C 位为中心取三人（左邻 / C 位 / 右邻），
## 左右切换就是在这张表上走一格，所以「谁在中间」永远等于当前主将。
func _stage_heroes() -> Array:
	if _roster.is_empty():
		return []
	var n := _roster.size()
	if n == 1:
		return [_roster[0]]
	var c: int = wrapi(_slot, 0, n)
	return [_roster[wrapi(c - 1, 0, n)], _roster[c], _roster[wrapi(c + 1, 0, n)]]


## 切换 C 位：重建三个立绘，新中位放大淡入，两侧跟着一起换人。
## remember=false 用于自动轮播：只换台上的人，不写存档——玩家进对战时用的主将
## 不该被几分钟没人操作的自转改掉。
func _rotate(step: int, remember: bool = true) -> void:
	if _roster.size() < 2 or _rotating:
		return
	_slot = _next_slot(_slot, step, _roster.size())
	_hero = _roster[_slot]
	if remember:
		SaveData.remember_hero(_hero.id)
		SaveData.save_game()
	_rebuild_figures(true)
	_restart_auto()


## 环形表上走一位（表尾接表头）。抽成纯函数，测试可以直接验边界。
static func _next_slot(slot: int, step: int, n: int) -> int:
	if n <= 1:
		return 0
	return wrapi(slot + step, 0, n)


## 切到指定英雄（点侧翼直接请他上 C 位）
func _rotate_to(hero_id: String) -> void:
	for i in _roster.size():
		if _roster[i].id == hero_id:
			if i != _slot:
				_slot = i
				_hero = _roster[i]
				SaveData.remember_hero(_hero.id)
				SaveData.save_game()
				_rebuild_figures(true)
				_restart_auto()
			else:
				Router.go("hero_select")
			return


## 重建英雄台的三个人像（旧节点立刻出树，避免一帧里堆五个人）
func _rebuild_figures(animate: bool) -> void:
	if _stage_row == null:
		return
	for f in _figures:
		var old_node: Node = f["node"]
		if old_node != null and old_node.get_parent() == _stage_row:
			_stage_row.remove_child(old_node)
			old_node.queue_free()
	_figures.clear()
	# 主位按位置判定：环形三人组里中间那位永远是 C 位。用 id 比对的话，
	# 自动轮播换了 _hero 之外的英雄时会把高亮留在已经站到侧翼的人身上。
	var heroes := _stage_heroes()
	var main_i: int = 1 if heroes.size() >= 3 else 0
	for i in heroes.size():
		var h: HeroData = heroes[i]
		if h == null:
			continue
		_stage_row.add_child(_hero_figure(h, i == main_i, _stage_narrow))
	_apply_stage_size(_stage_narrow)
	if animate:
		_play_stage_intro()

func _fit_stage() -> void:
	_apply_stage_size(false)


func _fit_stage_narrow() -> void:
	_apply_stage_size(true)


## 人像高度按视口反算，锁立绘原始比例（341×512）；侧翼比主将矮 26%。
func _apply_stage_size(narrow: bool) -> void:
	if _figures.is_empty():
		return
	var vp := get_viewport_rect().size
	# 竖屏：人像要给下面的两个大按钮让出位置，给 560 封顶；宽屏按视口比例算。
	var top := 500.0 if narrow else vp.y * 0.17
	var ratio := 0.92 if narrow else 0.85
	var cap := 560.0 if narrow else 540.0
	var h := clampf((vp.y - top) * ratio, 220.0, cap)
	# 侧翼比例：竖屏并排放不下三个人，让两侧往中间叠一点（舞台纵深），
	# 中间那位才能画得够大。宽屏留 6px 缝，不叠。
	var side_ratio := 0.72 if narrow else 0.74
	var overlap := 0.20 if narrow else 0.0
	# 可用宽必须按 ScreenBase 的实际边距算：带左侧导航栏时左内边距是
	# 「安全距 + 导航栏宽 + 12」≈159，不是猜的 120；少算就会把行动列顶出右边界。
	var side_w := 0.0 if narrow else float(SIDE_W) + 18.0
	var pad_l := 24.0
	var pad_r := 24.0
	if _margin != null:
		pad_l = float(_margin.get_theme_constant("margin_left"))
		pad_r = float(_margin.get_theme_constant("margin_right"))
	if narrow:
		pad_l = 40.0
		pad_r = 40.0
	var avail_w: float = maxf(240.0, vp.x - pad_l - pad_r - side_w)
	# 立绘已按 alpha 裁到人物本身，图的高 = 人物的像素高。框按「图真实比例」定尺寸，
	# 三个人物按同一 h 缩放 → 视觉身高一致，脚底也都踩在框底，名字才能对齐。
	# 宽图（坐姿、横向构图）不能被当成竖图铺满，否则总宽会失控。
	var widths: Array = []
	var side_sum := 0.0
	for f in _figures:
		var w := (h if bool(f["main"]) else h * side_ratio) * _fig_aspect(f)
		widths.append(w)
		if not bool(f["main"]):
			side_sum += w
	# 叠合量按「两侧实际宽度之和」扣，不拿一个侧翼的比例去代表两个人；
	# 逐个比例算，才能保证总宽正好落在可用宽内（之前两侧人像被屏幕边缘切掉）。
	var total: float = (widths as Array).reduce(func(a, b): return a + b, 0.0) - side_sum * overlap
	if total > avail_w and total > 0.0:
		h *= avail_w / total
	var sep := 6
	if narrow and _figures.size() > 1:
		sep = int(roundf(-side_sum * overlap / float(_figures.size() - 1)))
	for i in _figures.size():
		var f: Dictionary = _figures[i]
		var main: bool = f["main"]
		var fh := h if main else h * side_ratio
		var fw := fh * _fig_aspect(f)
		(f["holder"] as Control).custom_minimum_size = Vector2(roundf(fw), roundf(fh))
	# 舞台高度 = 人像 + 名字块 + 天头。Control 不会从子节点聚合最小尺寸，
	# 不显式给高度的话竖屏舞台是 0 高，人物会直接压到大按钮上。
	if _stage_host != null:
		_stage_host.custom_minimum_size = Vector2(_stage_host.custom_minimum_size.x, roundf(h + 78.0))
	if _stage_row != null:
		_stage_row.add_theme_constant_override("separation", sep)


func _fig_aspect(f: Dictionary) -> float:
	var tex: Texture2D = f.get("tex")
	if tex == null or tex.get_height() <= 0:
		return 341.0 / 512.0
	return float(tex.get_width()) / float(tex.get_height())


func _main_fig() -> Dictionary:
	for f in _figures:
		if bool(f["main"]):
			return f
	return {} if _figures.is_empty() else _figures[0]


func _side_fig() -> Dictionary:
	for f in _figures:
		if not bool(f["main"]):
			return f
	return _main_fig()


## 一个人像：立绘（透明底、底沿渐隐）+ 脚下名字。整块可点进选将页。
func _hero_figure(h: HeroData, is_main: bool, narrow: bool = false) -> Control:
	var fig := VBoxContainer.new()
	fig.add_theme_constant_override("separation", 6)
	# 宽屏：人像脚踩在舞台底线上；竖屏：上下留白均分，人像站在画面中部
	fig.size_flags_vertical = Control.SIZE_SHRINK_END
	fig.mouse_filter = Control.MOUSE_FILTER_STOP
	fig.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	var holder := Control.new()
	holder.custom_minimum_size = Vector2(300, 400)
	holder.size_flags_vertical = Control.SIZE_SHRINK_END
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fig.add_child(holder)

	var art := TextureRect.new()
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.texture = Database.hero_cut_texture(h.id)
	art.material = _cut_material()
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not is_main:
		# 侧翼压暗一档：主次靠亮度与高度区分，不靠画框
		art.modulate = Color(0.9, 0.92, 0.96, 0.86)
	holder.add_child(art)

	# 文字块固定 46 高、内部垂直居中：主将字大、侧翼字小，但名字中线在同一条线，
	# 否则三个人像底对齐后名字会高低错开，看着像没排。
	var text_box := Control.new()
	text_box.custom_minimum_size = Vector2(0, 46)
	text_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fig.add_child(text_box)
	var tv := UI.vbox(2)
	tv.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tv.alignment = BoxContainer.ALIGNMENT_CENTER
	tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_box.add_child(tv)

	var name_l := UI.label(Locale.hero_name(h),
			UI.FS_H3 if is_main else UI.FS_SMALL,
			UI.GOLD_BRIGHT if is_main else UI.TEXT_DIM)
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tv.add_child(name_l)
	var sub_text := "%s · %s" % [Locale.class_name_of(h.class_id), Locale.hero_kingdom(h)]
	var sub := UI.label(sub_text, UI.FS_TINY, UI.TEXT_DIM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tv.add_child(sub)

	# 手势：轻点 = 请他上 C 位（已经是 C 位就进选将页）；左右甩过 60px = 轮播翻页。
	_bind_swipe(fig, func() -> void: _rotate_to(h.id))
	_figures.append({"node": fig, "holder": holder, "main": is_main,
			"hero": h.id, "tex": art.texture})
	return fig


## 抠图人像的呈现：整体提亮一档（原画偏暗，深底上会糊），底沿 10% 淡出，
## 让人像像站在画面外的地面上，而不是被裁断。
static var _glow_mat: ShaderMaterial = null

func _stage_glow_material() -> ShaderMaterial:
	if _glow_mat != null:
		return _glow_mat
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
void fragment() {
	float d = distance(UV, vec2(0.5, 0.96));
	float a = smoothstep(0.62, 0.0, d) * 0.17;
	COLOR = vec4(0.99, 0.86, 0.64, a);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	_glow_mat = mat
	return mat


static var _cut_mat: ShaderMaterial = null

func _cut_material() -> ShaderMaterial:
	if _cut_mat != null:
		return _cut_mat
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform float bright = 1.18;
uniform float lift = 0.05;
// 立绘现在都是全身（孙膑带轮椅、老子骑青牛、坐姿带案几），底沿不能再像半身图那样
// 淡出 10%——那会把轮子、牛腿、案腿整段吃掉，看起来像"空骑""坐着没椅子"。
// 只留 2% 防止最底一行像素硬切，抬人交给地光 shader。
uniform float fade_bottom = 0.02;
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	c.rgb = clamp(c.rgb * bright + lift, 0.0, 1.0);
	float t = clamp((UV.y - (1.0 - fade_bottom)) / max(fade_bottom, 0.001), 0.0, 1.0);
	c.a *= 1.0 - t;
	COLOR = c;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	_cut_mat = mat
	return mat


func _stretch() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## 把一整块（容器 + 里面所有文字）变成可点击区。
## 子容器默认 STOP 会把点击吃掉，所以逐层改成 PASS，让事件冒到根节点。
func _make_clickable(c: Control, action: Callable) -> void:
	c.mouse_filter = Control.MOUSE_FILTER_STOP
	c.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_pass_mouse_to_parent(c)
	if not c.gui_input.is_connected(action):
		c.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				action.call())


func _pass_mouse_to_parent(n: Node) -> void:
	for ch in n.get_children():
		if ch is BaseButton:
			continue
		if ch is Control:
			(ch as Control).mouse_filter = Control.MOUSE_FILTER_PASS
		_pass_mouse_to_parent(ch)


func _rank_text() -> String:
	return "%s · %d" % [_rank_name(), Meta.rating]


func _rank_name() -> String:
	var id := str(Meta.current_rank()["id"])
	var tier := ["bronze", "silver", "gold", "diamond"]
	for t in tier:
		if id.begins_with(t):
			return t.capitalize()
	return id.capitalize()


# ── 行动区 ─────────────────────────────────────────────────

func _action_panel(narrow: bool = false) -> Control:
	# 行动区无底：大按钮自己就是画面，不再套一层板
	var p := UI.bare(0)
	if not narrow:
		p.custom_minimum_size = Vector2(SIDE_W, 0)
		p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	else:
		# 竖屏：按钮不要铺满整幅宽，限到 520 居中，两边留呼吸
		var vp := get_viewport_rect().size
		p.custom_minimum_size = Vector2(minf(520.0, vp.x - 80.0), 0)
		p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		p.size_flags_vertical = Control.SIZE_SHRINK_END

	var v := UI.vbox(10)
	p.add_child(v)

	var battle := UI.primary_button(Locale.t("home.btn_battle", {}, "Battle"))
	battle.custom_minimum_size = Vector2(0, 78)
	battle.pressed.connect(func() -> void: Router.go("hero_select"))
	v.add_child(battle)

	var online := UI.accent_button(
			Locale.t("home.pk", {}, "PK").replace("⚔", "").strip_edges(), "crimson", UI.FS_H3)
	online.custom_minimum_size = Vector2(0, 64)
	online.pressed.connect(func() -> void: Router.go("hero_select", {"mode": "online"}))
	v.add_child(online)

	v.add_child(UI.vspace(4))

	# 次级入口：一排无底图标 + 小字，收在行动列里，不和主行动抢视线
	var tiles := GridContainer.new()
	tiles.columns = 4
	tiles.add_theme_constant_override("h_separation", 2)
	tiles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for entry in [
		["adventure", "i_adventure", "home.btn_adventure", "Adventure"],
		["training", "i_training", "home.btn_training", "Training"],
		["quests", "i_quests", "home.btn_quests", "Quests"],
		["rank", "i_rank", "home.btn_leaderboard", "Ranked"],
	]:
		var scr := str(entry[0])
		tiles.add_child(_icon_tile(str(entry[1]),
				Locale.t(str(entry[2]), {}, str(entry[3])),
				func() -> void: Router.go(scr)))
	v.add_child(tiles)

	var guest := _guest_row()
	if guest != null:
		v.add_child(guest)
	return p


## 无底图标入口：一根线条图标 + 一行小字；整块（含文字）都是点击热区。
func _icon_tile(kind: String, text: String, action: Callable) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var b := UI.icon_button(kind, 28, text, 58)
	b.custom_minimum_size = Vector2(0, 58)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(action)
	box.add_child(b)
	var lb := UI.label(text, UI.FS_SMALL, UI.TEXT_DIM)
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.clip_text = true
	lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lb.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	lb.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			action.call())
	box.add_child(lb)
	return box


func _do_checkin(btn: Button) -> void:
	if btn.disabled:
		return
	btn.disabled = true
	var res: Dictionary = await Api.checkin()
	if bool(res.get("success", false)):
		var gold := int(res.get("gold", 0))
		var streak := int(res.get("streak", 0))
		# 服务端 /api/checkin 已经加过金币并写了流水，这里不能再 add_gold，
		# 否则同一笔奖励发两遍、本地金币虚高。用 goldTotal 做权威对齐。
		if res.has("goldTotal"):
			Meta.gold = int(res.get("goldTotal", Meta.gold))
			Meta.currency_changed.emit(Meta.gold, Meta.gems, Meta.dust)
			Meta.save_game()
		# 【SEC-08/RK-07】服务端成功但缺 goldTotal：不再本地 add_gold 兜底——
		# 「失败/缺字段就本地发钱」是造值通道。余额以服务端为准，
		# 下一次余额对齐（sync_balance_from_server）会跟上。
		if gold > 0:
			Meta.log_txn("checkin", gold, "gold", "daily")
		# 签到现在是个图标按钮：成功反馈走 tooltip，不要在图标上叠一行文字
		UI.set_tip(btn, Locale.t("home.checkin_done", {"streak": str(streak)}, "Checked in"))
		# 服务端重复签到 already:true：不冒充「签到成功 +0」
		if bool(res.get("already", false)):
			toast(Locale.t("common.checkin_already", {}, "Already checked in today"))
			return
		# 源端区分「普通签到」与「连击含额外奖励」两种提示
		var bonus := int(res.get("bonus", 0))
		if bonus > 0:
			toast(Locale.t("home.checkin_bonus",
					{"streak": str(streak), "gold": str(int(res.get("goldTotal", gold)))},
					"Day %s streak! +%d" % [str(streak), gold]))
		else:
			toast(Locale.t("home.checkin_ok", {"gold": str(gold)}, "Checked in"))
	else:
		btn.disabled = false
		toast(Locale.t("home.checkin_failed", {}, "Check-in failed"))


## 游客提示：源端只在未登录时出现，点「去注册」进注册页
func _guest_row() -> Control:
	if Api.has_account():
		return null
	var row := UI.hbox(10)
	row.custom_minimum_size = Vector2(0, 38)
	# 这句在各语言都不短。直接放进 HBox 时 Label 的最小宽度 = 整句宽度，
	# 会把「去注册」挤出卡片；换行又会长高把下面的统计卡顶出屏幕。
	# 所以套一层固定高度的裁剪容器，单行显示 + 省略号。
	var holder := Control.new()
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.custom_minimum_size = Vector2(0, 20)
	holder.clip_contents = true
	var lb := UI.label(Locale.t("home.guest_hint", {}, "Guest mode"), UI.FS_TINY, UI.GOLD_DIM)
	lb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lb.clip_text = true
	lb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	holder.add_child(lb)
	row.add_child(holder)
	var go := UI.button(Locale.t("home.guest_register", {}, "Register"), UI.FS_TINY)
	go.custom_minimum_size = Vector2(84, 38)
	go.pressed.connect(func() -> void: Router.go("account", {"mode": "register"}))
	row.add_child(go)
	return row


func _more_btn() -> Button:
	# 与设置、账户按钮同一种控件（实心按钮），图标用 IconPainter 现画三点，
	# 不再用文字「更多」——三个按钮排在一起时文字版明显像另一种控件。
	var b := UI.icon_button("more", 26, Locale.t("home.more", {}, "More"), 54)
	b.pressed.connect(_show_more_menu)
	return b


## 更多菜单：邀请好友 / 客服 / 皮肤 / 法律 / 登录或登出 / 删除账号。
## 源端是顶栏 PopupMenu，这里用居中面板，窄屏也不会挤出屏幕。
func _show_more_menu() -> void:
	var layer := _overlay(110)
	var box: VBoxContainer = layer.get_meta("box")
	box.add_child(UI.title(Locale.t("home.more", {}, "More"), UI.FS_H3, UI.GOLD))
	box.add_child(UI.hsep(1, UI.HAIRLINE))

	var items: Array = [
		["i_online", "home.invite_friends", "Invite friends", _show_invite],
		["i_quests", "home.contact_support", "Contact support", _show_support],
		["i_transactions", "home.legal", "Legal", func() -> void: Router.go("legal")],
		["i_online", "home.download_title", "Get the app", _show_download],
	]
	if Api.has_account():
		items.append(["i_rank", "home.logout", "Sign out", _do_logout])
		items.append(["i_achievements", "home.delete_account", "Delete account", _confirm_delete])
	else:
		items.append(["i_rank", "home.login", "Sign in",
				func() -> void: Router.go("account", {"mode": "login"})])
	# 退出游戏：桌面与移动都可用，不藏在设置里
	items.append(["exit", "game.exit", "Exit", _do_quit])
	for it in items:
		var row := UI.menu_row(str(it[0]), Locale.t(str(it[1]), {}, str(it[2])), UI.FS_SMALL)
		row.custom_minimum_size = Vector2(0, 44)
		var cb: Callable = it[3]
		row.pressed.connect(func() -> void:
			layer.queue_free()
			cb.call())
		box.add_child(row)


func _do_quit() -> void:
	_confirm_dialog(Locale.t("game.exit", {}, "Exit"),
			Locale.t("game.exit_confirm_app", {}, "Leave the game?"),
			Locale.t("game.exit", {}, "Exit"),
			func() -> void:
				if Router.test_intercept:
					Router.test_calls.append({"action": "quit"})
					return
				get_tree().quit())


func _do_logout() -> void:
	Api.logout()
	toast(Locale.t("home.logout", {}, "Signed out"))
	Router.go("menu")


func _show_invite() -> void:
	if not Api.has_account():
		toast(Locale.t("home.invite_login_first", {}, "Sign in to share"))
		return
	# 站点域名是 wscard.games；之前这里写成了 yidian.games，分享出去是别人的站
	var link := "https://wscard.games/?ref=%s" % Api.player_id
	DisplayServer.clipboard_set(link)
	_confirm_dialog(Locale.t("home.invite_title", {}, "Invite friends"),
			"%s\n\n%s" % [Locale.t("home.invite_desc", {}, ""), link],
			Locale.t("common.close", {}, "Close"), func() -> void: pass)
	toast(Locale.t("invite.autocopied", {}, "Link copied"))


func _show_support() -> void:
	if not Api.has_account():
		toast(Locale.t("home.login_first_support", {}, "Sign in to contact support"))
		return
	var layer := _overlay(112, 520.0)
	var box: VBoxContainer = layer.get_meta("box")
	box.add_child(UI.title(Locale.t("support.title", {}, "Contact support"), UI.FS_H3, UI.GOLD))
	var msg := TextEdit.new()
	msg.custom_minimum_size = Vector2(460, 120)
	msg.placeholder_text = Locale.t("support.message_hint", {}, "Describe your issue")
	msg.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	box.add_child(msg)
	var contact := LineEdit.new()
	contact.placeholder_text = Locale.t("support.contact_hint", {}, "Contact (optional)")
	box.add_child(contact)
	var row := UI.hbox(10)
	row.alignment = BoxContainer.ALIGNMENT_END
	var cancel := UI.button(Locale.t("common.cancel", {}, "Cancel"))
	cancel.pressed.connect(func() -> void: layer.queue_free())
	row.add_child(cancel)
	var submit := UI.button(Locale.t("support.submit", {}, "Submit"))
	submit.pressed.connect(func() -> void: _submit_support(msg.text, contact.text, layer, submit))
	row.add_child(submit)
	box.add_child(row)


func _submit_support(message: String, contact: String, layer: CanvasLayer, btn: Button) -> void:
	if message.strip_edges() == "":
		toast(Locale.t("support.message_hint", {}, "Message required"))
		return
	btn.disabled = true
	var res: Dictionary = await Api.support_ticket(message, contact)
	if bool(res.get("ok", false)):
		toast(Locale.t("support.sent", {}, "Submitted"))
		layer.queue_free()
	else:
		btn.disabled = false
		toast(Locale.t("support.fail", {}, "Submit failed"))



## 删号：源端两次确认，第一次讲清后果，第二次要求永久删除
func _confirm_delete() -> void:
	_confirm_dialog(Locale.t("home.delete_account", {}, "Delete account"),
			Locale.t("home.delete_account_confirm_desc", {}, ""),
			Locale.t("home.delete_account", {}, "Delete"),
			_confirm_delete_again)


func _confirm_delete_again() -> void:
	_confirm_dialog(Locale.t("home.delete_account_again_title", {}, "Confirm again"),
			Locale.t("home.delete_account_again_desc", {}, ""),
			Locale.t("home.delete_account_confirm_btn", {}, "Delete permanently"),
			_do_delete_account)


func _do_delete_account() -> void:
	var ok: bool = await Api.delete_account()
	if ok:
		toast(Locale.t("home.delete_account_success", {}, "Account deleted"))
		Router.go("menu")
	else:
		toast(Locale.t("matchmaking.error", {}, "Network unavailable"))


## 通用弹层：CanvasLayer + 遮罩 + 居中面板，box 通过 meta 交回调用方填内容
func _overlay(layer_index: int, min_width: float = 340.0,
		ceremonial: bool = false) -> CanvasLayer:
	var layer := CanvasLayer.new()
	layer.layer = layer_index
	add_child(layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed:
			layer.queue_free())
	layer.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(center)
	var panel := PanelContainer.new()
	# 裁定 U-04：常规确认/设置弹窗走代码绘制 panel_style，避免 46px 花纹吃内容；
	# 只有开包/结算等仪式性弹窗才用描金木框。
	panel.add_theme_stylebox_override("panel",
			UI.framed_style(UI.PANEL, 48) if ceremonial else UI.panel_style(UI.PANEL, 24))
	panel.custom_minimum_size = Vector2(min_width, 0)
	center.add_child(panel)
	var box := UI.vbox(10)
	panel.add_child(box)
	layer.set_meta("box", box)
	return layer


## 确认弹窗：标题 + 正文 + 取消/确认
func _confirm_dialog(title_text: String, body_text: String, ok_text: String,
		cb: Callable) -> void:
	var layer := _overlay(115, 480.0)
	var box: VBoxContainer = layer.get_meta("box")
	box.add_child(UI.title(title_text, UI.FS_H3, UI.GOLD))
	var body := UI.label(body_text, UI.FS_SMALL, UI.TEXT_DIM)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(430, 0)
	box.add_child(body)
	var row := UI.hbox(10)
	row.alignment = BoxContainer.ALIGNMENT_END
	var cancel := UI.button(Locale.t("common.cancel", {}, "Cancel"))
	cancel.pressed.connect(func() -> void: layer.queue_free())
	row.add_child(cancel)
	var ok := UI.accent_button(ok_text, "danger", UI.FS_SMALL)
	ok.custom_minimum_size = Vector2(0, UI.touch_min_h(44))
	ok.pressed.connect(func() -> void:
		layer.queue_free()
		cb.call())
	row.add_child(ok)
	box.add_child(row)


# ── 公告 ───────────────────────────────────────────────────

## 系统公告（/api/announcements）：写进副行，不占布局高度，点 ▸ 展开全文
func _load_news() -> void:
	# 服务端公告表只有 zh / en 两种语言，按 locale 精确匹配。
	# 直接传完整 locale 的话，ja/de/th 等 8 种语言一律查不到 → 公告区永久空白。
	# 与 Flutter 版一致：zh / zh_TW 用简体中文，其余一律落到英文。
	var news_lang: String = "zh" if Locale.code.begins_with("zh") else "en"
	_news_items = await Api.announcements(news_lang)
	if _news_items.is_empty() or not is_instance_valid(_news_label):
		return
	# 多条公告轮换：Flutter 是每 4 秒切下一条（announcement_bar.dart:90-100），
	# 之前 Godot 只显示第 1 条，管理员发 2 条以上后面的永远没人看见。
	_news_index = 0
	_show_news_item()
	if _news_items.size() > 1:
		if _news_timer == null:
			_news_timer = Timer.new()
			_news_timer.wait_time = 4.0
			_news_timer.timeout.connect(_on_news_tick)
			add_child(_news_timer)
		_news_timer.start()
	elif _news_timer != null:
		_news_timer.stop()


func _on_news_tick() -> void:
	if _news_items.is_empty():
		return
	_news_index = (_news_index + 1) % _news_items.size()
	_show_news_item()


func _show_news_item() -> void:
	if not is_instance_valid(_news_label) or _news_items.is_empty():
		return
	var item: Dictionary = _news_items[_news_index % _news_items.size()]
	# 服务端标题带 emoji，随包字体没有这些字形，不清洗就是一排方框
	var title := TextSanitizer.clean(str(item.get("title", "")))
	if title == "":
		title = TextSanitizer.clean(str(item.get("content", ""))).replace("\n", " ")
	if title == "":
		return
	_news_label.text = title
	UI.set_tip(_news_label, title)
	if is_instance_valid(_announce_bar):
		_announce_bar.visible = true
	_news_more.visible = true


## 测试用：塞一条假公告，验证长标题只截断不换行
func debug_news() -> void:
	if not is_instance_valid(_news_label):
		return
	_news_label.text = "维护公告：12 月 11 日 02:00 - 04:00 例行维护，期间无法登录"
	UI.set_tip(_news_label, _news_label.text)
	if is_instance_valid(_announce_bar):
		_announce_bar.visible = true
	_news_more.visible = true


func _show_news() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 110
	add_child(layer)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.05, 0.86)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UI.framed_style(UI.PANEL, 26))
	panel.custom_minimum_size = Vector2(680, 0)
	var box := UI.vbox(12)
	panel.add_child(box)
	center.add_child(panel)
	box.add_child(UI.title(Locale.t("home.announce", {}, "News"), UI.FS_H3, UI.GOLD))
	box.add_child(UI.hsep(1, UI.HAIRLINE))
	for item in _news_items:
		box.add_child(UI.title(TextSanitizer.clean(str(item.get("title", ""))),
				UI.FS_H3, UI.TEXT))
		var body := UI.label(TextSanitizer.clean(str(item.get("content", ""))),
				UI.FS_SMALL, UI.TEXT_DIM)
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.custom_minimum_size = Vector2(560, 0)
		box.add_child(body)
		box.add_child(UI.vspace(6))
	var close := UI.button(Locale.t("common.close", {}, "Close"))
	close.pressed.connect(func() -> void: layer.queue_free())
	var wrap := UI.hbox(0)
	wrap.alignment = BoxContainer.ALIGNMENT_CENTER
	wrap.add_child(close)
	box.add_child(wrap)

# ── 客户端下载（源端 _buildDownloadSection）───────────────────
#
# 地址与源端 home_screen.dart 常量逐字一致：iOS 走 App Store，
# Android 走 Google Play（国内直连不稳，另给 itch.io 镜像），
# 再留一条历史版本直连，最新包出问题时可以回退。

const DL_IOS := "https://apps.apple.com/app/id6782076699"
const DL_ANDROID := "https://play.google.com/store/apps/details?id=com.zgcard.warring_states_card"
const DL_ITCH := "https://guoyuli.itch.io/warring-states-card/purchase"
const DL_HISTORY := [
	["v1.0.0 (2026-08-17)",
			"https://dl-production-4a3d.up.railway.app/dl/app-arm64-v8a-release-1.0.0-20260817.apk"],
]


func _show_download() -> void:
	var layer := _overlay(110, 520.0)
	var box: VBoxContainer = layer.get_meta("box")
	box.add_child(UI.title(Locale.t("home.download_title", {}, "Get the app"), UI.FS_H3, UI.GOLD))
	var ver := Locale.t("home.version", {}, "")

	# Android 组：推荐项 + 历史版本 + 海外镜像
	box.add_child(UI.label("%s · %s · %s" % [
			Locale.t("home.download_android", {}, "Android"),
			Locale.t("home.download_recommended", {}, "Recommended"), ver],
			UI.FS_SMALL, UI.TEXT_DIM))
	_dl_row(box, Locale.t("home.download_recommended", {}, "Recommended") + " · Google Play",
			"Google Play · " + ver, DL_ANDROID)
	for item in DL_HISTORY:
		_dl_row(box, Locale.t("home.download_legacy", {}, "Previous versions"),
				str(item[0]), str(item[1]))
	_dl_row(box, Locale.t("home.download_android_mirror", {}, "itch.io"), "itch.io · " + ver, DL_ITCH)

	box.add_child(UI.hsep(1, UI.HAIRLINE))

	# iOS 组：只给商店链接
	box.add_child(UI.label("%s · App Store · %s" % [
			Locale.t("home.download_ios", {}, "App Store"), ver], UI.FS_SMALL, UI.TEXT_DIM))
	_dl_row(box, Locale.t("home.download_ios", {}, "App Store"), "App Store", DL_IOS)

	var close := UI.ghost_button(Locale.t("common.close", {}, "Close"), UI.FS_SMALL)
	close.custom_minimum_size = Vector2(0, 38)
	close.pressed.connect(func() -> void: layer.queue_free())
	box.add_child(close)


## 一行下载项：主文本 + 灰色副文本，点了用系统浏览器打开
func _dl_row(box: VBoxContainer, label_text: String, sub_text: String, url: String) -> void:
	var b := UI.menu_row("i_online", label_text, UI.FS_SMALL)
	b.custom_minimum_size = Vector2(0, 46)
	var sub := UI.label(sub_text, UI.FS_TINY, UI.TEXT_DIM)
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sub.position = Vector2(14, 28)
	b.add_child(sub)
	b.pressed.connect(func() -> void:
		if not Router.open_external(url):
			OS.shell_open(url))
	box.add_child(b)


# ── 本周试用卡牌（源端 _checkWeeklyTrial + _WeeklyTrialDialog）────
#
# 游客不弹（源端要求已注册邮箱）；每周首次进主页弹一次，
# 展示本周 8 张未拥有的试用卡——这些卡在卡组编辑器和收藏页都能直接用。

## 当前周序号：2024-01-01 起算的自然周，与 DeckStore.trial_ids() 同一基准
func _trial_week() -> int:
	return int((Time.get_unix_time_from_system() - 1704067200.0) / 604800.0)


func _check_weekly_trial() -> void:
	if not Api.has_paid_account():
		return
	var week := _trial_week()
	if Meta.last_trial_week == week:
		return
	var trials: Dictionary = Decks.trial_ids()
	if trials.is_empty():
		return
	var cards: Array = []
	for c in Database.all_cards():
		if trials.has(c.base_id):
			cards.append(c)
	if cards.is_empty():
		return
	# 排序同源端：稀有度优先，同稀有度按费用
	cards.sort_custom(func(a: CardData, b: CardData) -> bool:
		if a.rarity != b.rarity:
			return a.rarity < b.rarity
		return a.cost < b.cost)

	var layer := _overlay(112, 700.0)
	var box: VBoxContainer = layer.get_meta("box")
	box.add_child(UI.title(Locale.t("home.trial_weekly_title", {}, "This week's trial cards"),
			UI.FS_H3, UI.GOLD))
	var desc := UI.label(Locale.t("home.trial_weekly_desc", {},
			"8 random cards each week, refreshed next week"), UI.FS_SMALL, UI.TEXT_DIM)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(640, 0)
	box.add_child(desc)

	var grid := GridContainer.new()
	grid.columns = 8
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	for c in cards:
		var cell := UI.vbox(2)
		var view := CardView.new()
		view.setup(c, "small", false)
		view.resize_to(Vector2(84, 112))
		cell.add_child(view)
		# 源端每张试用卡下面带一行「{稀有度} · {费用}费」（home.trial_cost）
		cell.add_child(UI.label(Locale.t("home.trial_cost",
				{"rarity": Locale.rarity_name(c.rarity), "cost": str(c.cost)},
				"%s · %d" % [Locale.rarity_name(c.rarity), c.cost]),
				UI.FS_TINY, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
		grid.add_child(cell)
	box.add_child(grid)

	var ok := UI.primary_button(Locale.t("home.trial_accept", {}, "Accept"))
	ok.custom_minimum_size = Vector2(0, UI.touch_min_h(44))
	ok.pressed.connect(func() -> void: layer.queue_free())
	box.add_child(ok)

	# 弹过就记账，换周前不再打扰（源端 lastTrialWeek）
	Meta.last_trial_week = week
	Meta.save_game()
