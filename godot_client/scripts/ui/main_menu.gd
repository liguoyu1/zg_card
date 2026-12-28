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
## 本次运行的签到态：服务端 /api/checkin 只在「领取」时返回 streak，没有只读查询，
## 所以面板靠这里记住刚领到的连击天数，关掉再点开还是同一格亮着。
var _ck_streak: int = 0
var _ck_today_done: bool = false
var _news_more: LinkButton = null
var _news_label: Label = null
var _announce_bar: PanelContainer = null
var _news_items: Array = []
var _news_index: int = 0
var _news_timer: Timer = null
var _gold_label: Label = null
var _gems_label: Label = null
## 顶栏那枚头像：换头像后只改它的贴图，不重建整条顶栏
var _top_avatar: RankAvatar = null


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
	head.custom_minimum_size = Vector2(0, 68)
	head.add_child(_player_chip())
	head.add_child(_v_rule())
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
	var row := UI.hbox(12)
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var signed_in := Api.has_account() and Api.player_name != ""
	var shown := Api.player_name if signed_in else Locale.t("auth.login", {}, "Login")
	row.add_child(_avatar_disc(shown.substr(0, 1).to_upper(), 54))

	# 顶栏只留「头像（段位边框） + 名字」。段位不再写成一行 Bronze · 980 小字：
	# 水平等级交给头像外圈的颜色与材质，具体段位名、胜点、场次、胜率收进
	# 点头像弹出的资料卡（_open_profile），顶栏就干净了。
	var col := UI.vbox(5)
	col.add_theme_constant_override("separation", 5)
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var name_l := UI.label(shown, UI.FS_H3, UI.TEXT if signed_in else UI.GOLD_BRIGHT)
	name_l.add_theme_font_override("font", UI.title_font())
	name_l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	name_l.add_theme_constant_override("shadow_offset_y", 1)
	# 用省略号而不是 clip_text：clip_text 会把 Label 的最小宽度算成 0，
	# 名字在 HBox 里就被压成一条 0 宽的竖缝（真机上只剩头像和分隔线）。
	name_l.clip_text = false
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_l.custom_minimum_size = Vector2(90, 0)
	name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(name_l)

	if not signed_in:
		var sub := UI.label(Locale.t("home.guest_hint", {}, "Guest mode"),
				UI.FS_TINY, UI.TEXT_DIM)
		sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(sub)
	row.add_child(col)

	_make_clickable(row, func() -> void:
		if signed_in:
			_open_profile()
		else:
			Router.go("account", {"mode": "login"}))
	return row


## 头像即段位章：外圈颜色/材质直接说明水平，不再另外挂一枚段位小字。
## 玩家在头像库里挑了英雄头像，这里画的就是那张圆形头像图，金属环照旧表达段位。
func _avatar_disc(text: String, px: int = 36) -> Control:
	var av := RankAvatar.new()
	av.custom_minimum_size = Vector2(px, px)
	av.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	av.mouse_filter = Control.MOUSE_FILTER_IGNORE
	av.setup(text, str(Meta.current_rank()["id"]), int(px * 0.38), _avatar_tex())
	_top_avatar = av
	return av


## 当前头像贴图：没挑过就返回 null，回落到名字首字章
func _avatar_tex() -> Texture2D:
	if Meta.avatar_hero == "":
		return null
	return Database.hero_avatar_texture(Meta.avatar_hero)


## 换完头像后同步顶栏那一枚（弹层里的格子自己就地刷新，不重建）
func _refresh_avatar_visuals() -> void:
	if _top_avatar == null or not is_instance_valid(_top_avatar):
		return
	_top_avatar.avatar_tex = _avatar_tex()
	_top_avatar.queue_redraw()


## 玩家资料卡：点左上头像弹出。段位在顶栏只用边框颜色表达，所有读数
## （段位名、胜点、距下一段、等级、场次、胜场、胜率、最长连胜）都在这里说清楚。
func _open_profile() -> void:
	var layer := _overlay(118, 540.0)
	var box: VBoxContainer = layer.get_meta("box")
	var shown := Api.player_name if Api.player_name != "" else Locale.t("auth.not_signed_in", {}, "Guest")
	var rank_id := str(Meta.current_rank()["id"])
	var tier := RankAvatar.tier_of(rank_id)
	var tone := RankAvatar.tier_color(tier)

	box.add_child(UI.label(Locale.t("profile.title", {}, "Player"), UI.FS_TINY, Color(0.74, 0.68, 0.58)))

	var head := UI.hbox(18)
	# 头像列：大头像 + 下面一行「更换头像」。玩家想换头像的第一反应就是点自己
	# 这张脸，不该被逼去设置页里翻二级菜单。
	var av_col := UI.vbox(6)
	av_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var av := RankAvatar.new()
	av.custom_minimum_size = Vector2(92, 92)
	av.setup(shown.substr(0, 1).to_upper(), rank_id, 34, _avatar_tex())
	av_col.add_child(av)
	var edit_l := UI.label(Locale.t("profile.change_avatar", {}, "Change avatar"),
			UI.FS_TINY, Color(UI.GOLD, 0.92))
	edit_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	av_col.add_child(edit_l)
	_make_clickable(av_col, func() -> void: _open_avatar_picker(layer))
	head.add_child(av_col)

	var info := UI.vbox(7)
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(UI.title(shown, UI.FS_H2, UI.TEXT))
	info.add_child(UI.label(RankAvatar.rank_label(rank_id), UI.FS_SMALL, tone))

	var pts := UI.hbox(8)
	pts.add_child(UI.label(str(Meta.rating), UI.FS_BODY, UI.GOLD_BRIGHT))
	var next := Meta.rank_next_delta()
	var hint := Locale.t("home.rank_capped", {}, "Top rank reached") if next < 0 			else Locale.t("home.rank_next", {"points": str(next)}, "%d points to the next rank" % next)
	pts.add_child(UI.label(hint, UI.FS_TINY, UI.TEXT_DIM))
	info.add_child(pts)
	head.add_child(info)
	box.add_child(head)

	# 段内进度：每 200 分一段，到顶就满格
	var span := 200.0
	var base := float(Meta.current_rank()["min"])
	var frac := 1.0 if next < 0 else clampf((float(Meta.rating) - base) / span, 0.0, 1.0)
	var bar := _RankProgress.new()
	bar.custom_minimum_size = Vector2(0, 14)
	bar.frac = frac
	bar.tone = tone
	box.add_child(bar)
	box.add_child(UI.hsep(1, Color(UI.GOLD, 0.18)))

	var stats := [
		[str(Meta.level), Locale.t("game.level", {}, "Level")],
		[str(int(Meta.stats.get("totalMatches", 0))), Locale.t("game.matches", {}, "Matches")],
		[str(int(Meta.stats.get("winCount", 0))), Locale.t("game.wins", {}, "Wins")],
		["%d%%" % Meta.win_rate(), Locale.t("game.win_rate", {}, "Win rate")],
		[str(Meta.best_streak), Locale.t("leaderboard.streak", {}, "Best streak")],
	]
	# 数据格：大号数字 + 暖灰小标签，上下两行。不用 UI.stat_chip 是因为它的
	# 标签色偏冷青，压在棕色弹窗底上像一行链接。
	var row := UI.hbox(8)
	for it in stats:
		var cell := UI.vbox(2)
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var num := UI.label(str(it[0]), UI.FS_H2, UI.TEXT)
		num.add_theme_font_override("font", UI.title_font())
		num.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.5))
		num.add_theme_constant_override("shadow_offset_y", 1)
		cell.add_child(num)
		cell.add_child(UI.label(str(it[1]), UI.FS_TINY, Color(0.66, 0.61, 0.54)))
		row.add_child(cell)
	box.add_child(row)

	var btns := UI.hbox(10)
	btns.alignment = BoxContainer.ALIGNMENT_END
	var close := UI.button(Locale.t("general.close", {}, "Close"))
	close.custom_minimum_size = Vector2(0, UI.touch_min_h(44))
	close.pressed.connect(func() -> void: layer.queue_free())
	btns.add_child(close)
	# 金色铜牌（bronze = 金材质）。之前传 "gold" 不在 accent_button 的材质表里，
	# 会掉到紫色兜底，弹窗里冒出一个和全站都不搭的紫边按钮。
	var acc := UI.accent_button(Locale.t("profile.account", {}, "Account"), "bronze", UI.FS_SMALL)
	acc.custom_minimum_size = Vector2(0, UI.touch_min_h(44))
	acc.pressed.connect(func() -> void:
		layer.queue_free()
		Router.go("account"))
	btns.add_child(acc)
	box.add_child(btns)


## 头像库：21 位英雄的圆形头像一排排铺开，点一张立刻换，没有「选中→确定」两步。
## 选头像这种零成本、随时能改的操作，多一步确认只是多一次点击。
func _open_avatar_picker(layer: Control = null) -> void:
	if layer != null:
		layer.queue_free()
	var vw := get_viewport_rect().size.x
	var narrow := vw < 900.0
	var picker := _overlay(119, minf(880.0 if not narrow else 560.0, vw - 72.0))
	var box: VBoxContainer = picker.get_meta("box")
	var cells: Dictionary = {}
	# 打开后 220ms 内不认格子上的点击：真机上从资料卡点「更换头像」是同一次触摸，
	# 弹层的按下事件会跟着穿透进来，实测会直接替玩家选了第一格（孙膑）。
	var opened_ms := Time.get_ticks_msec()

	var top := UI.hbox(10)
	var title_l := UI.title(Locale.t("avatar.title", {}, "Choose portrait"), UI.FS_H3, UI.GOLD)
	title_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title_l)
	# 恢复默认做成一条纯文字链接：它只是「换回名字首字」，用不着一个按钮的分量，
	# 带框的按钮立在标题旁边只会跟 21 个头像抢注意力。
	var reset := LinkButton.new()
	reset.text = Locale.t("avatar.default", {}, "Default")
	reset.add_theme_font_size_override("font_size", UI.FS_TINY)
	reset.add_theme_color_override("font_color", Color(0.72, 0.66, 0.56))
	reset.add_theme_color_override("font_hover_color", UI.GOLD_BRIGHT)
	reset.add_theme_color_override("font_pressed_color", UI.GOLD)
	reset.focus_mode = Control.FOCUS_NONE
	reset.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	reset.custom_minimum_size = Vector2(0, UI.touch_min_h(36))
	reset.pressed.connect(func() -> void:
		if Time.get_ticks_msec() - opened_ms < 220:
			return
		Meta.set_avatar_hero("")
		_refresh_avatar_visuals()
		_paint_avatar_cells(cells, ""))
	top.add_child(reset)
	box.add_child(top)

	var hint := Locale.t("avatar.hint", {}, "")
	if hint != "":
		box.add_child(UI.label(hint, UI.FS_TINY, Color(0.66, 0.61, 0.54)))

	var cols := 7 if not narrow else 4
	var grid := UI.auto_grid(104, cols, 8)
	for hd in Database.all_heroes():
		grid.add_child(_avatar_pick_cell(hd.id, cells, opened_ms))
	# 21 格在宽屏是 3 行、窄屏 4 列要 6 行，短屏会把底部的关闭键顶出屏幕。
	# 网格固定在一个算出来的高度里并允许拖动，弹层高度就永远可控。
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var rows := int(ceil(float(Database.all_heroes().size()) / float(cols)))
	var rows_h := minf(float(rows) * 136.0, get_viewport_rect().size.y - 280.0)
	scroll.custom_minimum_size = Vector2(0, maxf(136.0, rows_h))
	scroll.add_child(grid)
	UI.drag_scroll(scroll)
	box.add_child(scroll)

	var foot := UI.hbox(10)
	foot.alignment = BoxContainer.ALIGNMENT_END
	var close := UI.button(Locale.t("general.close", {}, "Close"))
	close.custom_minimum_size = Vector2(0, UI.touch_min_h(44))
	# 关掉头像库回到资料卡：玩家刚换了头像，下一眼就该看到自己那枚大头像
	# 换成了新图，而不是被丢回主页再自己点一次头像。
	close.pressed.connect(func() -> void:
		picker.queue_free()
		_open_profile())
	foot.add_child(close)
	box.add_child(foot)


## 头像库的一格：圆形头像 + 英雄名。选中态是「头像底下透出一圈金色 + 名字提亮」，
## 不加方框 —— 21 个方框排成一片，看着像表格，不像头像库。
func _avatar_pick_cell(hero_id: String, cells: Dictionary, opened_ms: int) -> Control:
	var picked := hero_id == Meta.avatar_hero
	var col := UI.vbox(6)
	col.alignment = BoxContainer.ALIGNMENT_CENTER

	var ring := PanelContainer.new()
	ring.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ring.add_theme_stylebox_override("panel", _avatar_cell_style(picked))
	# 这里刻意不用 RankAvatar：21 个并排时 21 圈段位色金属环会把头像本身压住，
	# 而且这一屏是「挑图」不是「比段位」。段位仍由顶栏和资料卡那枚头像表达，
	# 那两处才是玩家看自己水平的地方。
	var pic := TextureRect.new()
	pic.texture = Database.hero_avatar_texture(hero_id)
	pic.custom_minimum_size = Vector2(88, 88)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ring.add_child(pic)
	col.add_child(ring)

	var name_l := UI.label(Database.hero_display_name(hero_id), UI.FS_TINY,
			UI.GOLD_BRIGHT if picked else Color(0.70, 0.66, 0.60))
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(name_l)

	cells[hero_id] = {"ring": ring, "label": name_l}
	_make_clickable(col, func() -> void:
		if Time.get_ticks_msec() - opened_ms < 220:
			return
		if not Meta.set_avatar_hero(hero_id):
			return
		# 就地改选中态：重建整片网格会让刚点的头像闪一下，手感很差
		_paint_avatar_cells(cells, hero_id)
		_refresh_avatar_visuals())
	return col


## 把一整片格子的选中态刷成 current 那一张（空串 = 全是未选中）
func _paint_avatar_cells(cells: Dictionary, current: String) -> void:
	for hid in cells:
		var rec: Dictionary = cells[hid]
		var on := str(hid) == current
		(rec["ring"] as PanelContainer).add_theme_stylebox_override("panel",
				_avatar_cell_style(on))
		(rec["label"] as Label).add_theme_color_override("font_color",
				UI.GOLD_BRIGHT if on else Color(0.70, 0.66, 0.60))


func _avatar_cell_style(selected: bool) -> StyleBoxFlat:
	var bg := Color(UI.GOLD, 0.14) if selected else Color(0, 0, 0, 0.28)
	var bd := Color(UI.GOLD, 0.92) if selected else Color(1, 1, 1, 0.06)
	# 88 头像 + 上下各 6 padding = 100，圆角 50 正好是一圈完整的圆
	return UI.stylebox(bg, 50, bd, 2, 6)


## 资料卡里的段内进度：一根 3px 细线 + 头端一枚亮点，不画框
class _RankProgress extends Control:
	var frac := 0.0
	var tone := Color.WHITE

	func _draw() -> void:
		var h := 3.0
		var y := size.y * 0.5
		draw_rect(Rect2(0, y - h * 0.5, size.x, h), Color(1, 1, 1, 0.10))
		if frac > 0.001:
			draw_rect(Rect2(0, y - h * 0.5, size.x * frac, h), tone)
			draw_circle(Vector2(size.x * frac, y), 4.2, tone)
			draw_circle(Vector2(size.x * frac, y), 7.0, Color(tone.r, tone.g, tone.b, 0.22))


## 顶栏里的极细分隔：玩家簇和货币是两组信息，靠一条 1px 竖线分开，
## 不用拉间距（间距会连带着把顶栏挤到没地方）。
func _v_rule() -> Control:
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(9, 30)
	holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var line := ColorRect.new()
	line.color = Color(UI.GOLD, 0.20)
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	line.offset_left = 4.0
	line.offset_right = -4.0
	line.offset_top = 4.0
	line.offset_bottom = -4.0
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(line)
	return holder


## 设置只留齿轮：文字按钮和玩家名挤在一起，看起来像两个输入框
func _settings_btn() -> Button:
	var b := UI.icon_button("settings", 32, Locale.t("general.settings", {}, "Settings"), 60)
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
	var b := UI.icon_button("bell", 32, Locale.t("home.announce", {}, "News"), 60)
	_news_icon = b
	b.pressed.connect(_show_news)
	return b


func _checkin_btn() -> Button:
	# 点礼盒不再"啪一下直接领完只弹一句 toast"，先开一条签到长条：
	# 七天的格子、连击天数、领取键都摆在一条横条上，玩家一眼看清今天签到哪一步。
	var b := UI.icon_button("gift", 32, Locale.t("home.btn_checkin", {}, "Check in"), 60)
	_checkin_icon = b
	b.pressed.connect(func() -> void: _open_checkin())
	return b

func _currency_bar() -> Control:
	# 货币不再是字体符号（◆ / ❖ 与全站的矢量线稿图标不是一套语言）：
	# 每种货币 = 一个 26px 线稿图标 + 紧随的数字，图标与数字同一基线。
	var row := UI.hbox(18)
	_gold_label = UI.label("")
	_gems_label = UI.label("")
	# 货币色只认币种：金币暖金、钻石玉青。顶栏与商店货架共用 UI.currency_color，
	# 否则同一枚钻石会出现"顶栏玉青、商店金色"的两种长相。
	for entry in [[_gold_label, "coin", UI.currency_color("coin")],
			[_gems_label, "gem", UI.currency_color("gem")]]:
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


## 一枚货币：26px 青铜剪影（金币 = 圆钱方孔，钻石 = 尖底宝石）+ 数字。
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
	# 人像脚底与名字都贴在舞台底线上。名牌加到「24px 名字 + 金线 + 12px 副标题」
	# 之后块高从 46 涨到 52，底部余量也必须跟着加到 34，否则副标题会被视口下沿切掉
	# （上一版就是 22 的余量配 54 的名牌，吴起下面的「兵家 · 卫」正好压在屏幕边上）。
	col.add_child(UI.vspace(34))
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
		_stage_host.custom_minimum_size = Vector2(_stage_host.custom_minimum_size.x, roundf(h + 98.0))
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
	text_box.custom_minimum_size = Vector2(0, 56)
	text_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fig.add_child(text_box)
	var tv := UI.vbox(1)
	tv.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tv.alignment = BoxContainer.ALIGNMENT_CENTER
	tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_box.add_child(tv)

	# 主将名字是这一屏的「名牌」：字号拉到 24 并加字距，侧翼降到 14 且压暗，
	# 三级差（24 / 14 / 12）而不是原来 20 / 14 / 12——差一档时远看是同一行字。
	var name_l := UI.label(Locale.hero_name(h),
			UI.FS_DISPLAY if is_main else UI.FS_SMALL,
			UI.GOLD_BRIGHT if is_main else Color(UI.TEXT_DIM, 0.86))
	name_l.add_theme_font_override("font", UI.title_font_spaced() if is_main else UI.title_font())
	name_l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	name_l.add_theme_constant_override("shadow_offset_y", 2)
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_l.custom_minimum_size = Vector2(0, 34)
	name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tv.add_child(name_l)
	# 主将名字下面一道短金线：把名字和「学派·国别」切开，也让名牌像一块悬牌，
	# 而不是两行小字贴在人物脚下。侧翼用同高度的透明占位，保证三个名牌的基线一致。
	var rule := UI.hsep(2, Color(UI.GOLD, 0.5) if is_main else Color(0, 0, 0, 0))
	rule.custom_minimum_size = Vector2(34, 2)
	rule.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tv.add_child(rule)
	var sub_text := "%s · %s" % [Locale.class_name_of(h.class_id), Locale.hero_kingdom(h)]
	var sub := UI.label(sub_text, UI.FS_TINY,
			Color(UI.GOLD_DIM, 0.9) if is_main else Color(UI.TEXT_DIM, 0.72))
	sub.custom_minimum_size = Vector2(0, 16)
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


## 段位章颜色：铜 / 银 / 金 / 钻，让段位在小字里也有颜色可称。
func _rank_accent() -> Color:
	var id := str(Meta.current_rank()["id"])
	if id.begins_with("diamond"):
		return Color("#9fd0ea")
	if id.begins_with("gold"):
		return Color("#eccb74")
	if id.begins_with("silver"):
		return Color("#dfe6ee")
	return Color("#dcab7d")


func _rank_name() -> String:
	var id := str(Meta.current_rank()["id"])
	var tier := ["bronze", "silver", "gold", "diamond"]
	for t in tier:
		if id.begins_with(t):
			return t.capitalize()
	return id.capitalize()


# ── 行动区 ─────────────────────────────────────────────────

func _action_panel(narrow: bool = false) -> Control:
	# 行动列：一条「操作台」，从下往上按重要度排——最下面是每日随手入口，
	# 中段是联机，主行动「开始对战」压在视线落点上，最上面才是冒险模式。
	# 整列贴底对齐（原来整块浮在画面中间，下半屏空一片，看着像没排完版）。
	var p := UI.bare(0)
	if not narrow:
		p.custom_minimum_size = Vector2(SIDE_W, 0)
		p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	else:
		var vp := get_viewport_rect().size
		p.custom_minimum_size = Vector2(minf(520.0, vp.x - 80.0), 0)
		p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		p.size_flags_vertical = Control.SIZE_SHRINK_END

	var v := UI.vbox(10)
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.alignment = BoxContainer.ALIGNMENT_END
	p.add_child(v)

	# 冒险模式：满宽横条，比主行动轻、比小盘重
	var adv := _wide_entry("i_adventure",
			Locale.t("home.btn_adventure", {}, "Adventure"), "",
			Color("#e3bd76"), func() -> void: Router.go("adventure"))
	adv.custom_minimum_size = Vector2(0, 52)
	v.add_child(adv)

	# 主行动：整列最重的一块，字最大、材质最亮
	var battle := UI.cta_card(Locale.t("home.btn_battle", {}, "Battle"), "", "gold", "sword",
			UI.FS_H2 + 6)
	battle.custom_minimum_size = Vector2(SIDE_W if not narrow else 0, 100)
	battle.pressed.connect(func() -> void: Router.go("hero_select"))
	v.add_child(battle)

	# 联机：同材质但降到第二档，字小两号、块矮一档
	var online := UI.cta_card(
			Locale.t("home.pk", {}, "PK").replace("⚔", "").strip_edges(), "",
			"crimson", "sword_cross", UI.FS_H3 + 4)
	online.custom_minimum_size = Vector2(SIDE_W if not narrow else 0, 72)
	online.pressed.connect(func() -> void: Router.go("hero_select", {"mode": "online"}))
	v.add_child(online)

	# 三级入口：三枚小盘，最靠下，随手可点
	var row := UI.hbox(8)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.custom_minimum_size = Vector2(0, 76)
	for e in [
		["training", "i_training", "home.btn_training", "Training", Color("#d8b878")],
		["quests", "i_quests", "home.btn_quests", "Quests", Color("#c99a5e")],
		["rank", "i_rank", "home.btn_leaderboard", "Ranks", Color("#b9a878")],
	]:
		var scr := str(e[0])
		row.add_child(_mini_entry(str(e[1]),
				Locale.t(str(e[2]), {}, str(e[3])), Color(e[4]),
				func() -> void: Router.go(scr)))
	v.add_child(row)

	var guest := _guest_row()
	if guest != null:
		v.add_child(guest)
	return p


## 次级主入口（冒险模式）：一条满宽横条，左图标、中标题、右箭头。
## 它不是主行动，但比旁边三枚小盘重一档——玩家第一眼要能落在这里。
func _wide_entry(kind: String, text: String, sub: String, accent: Color,
		action: Callable) -> Button:
	var b := Button.new()
	b.text = ""
	b.custom_minimum_size = Vector2(0, 60)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	UI.set_tip(b, text)
	# 冒险模式不再用「暗色横块 + 左侧金脊」：那块的材质跟旁边两块铜牌毫无关系，
	# 贴在原画上就是一条硬边压暗矩形，用户直接点出过这个问题。
	# 现在它和两个主行动共用同一套九宫铜牌，只把铜面压暗一档 —— 同一材质体系里
	# 靠「亮度 + 体量」分主次，而不是靠换一种完全不同的底。
	var normal := UI.plaque_style("gold", "normal")
	normal.modulate_color = Color(0.72, 0.70, 0.66)
	b.add_theme_stylebox_override("normal", normal)
	var hover := UI.plaque_style("gold", "hover")
	hover.modulate_color = Color(0.92, 0.90, 0.86)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", UI.plaque_style("gold", "pressed"))
	UI.wire_click(b)
	b.pressed.connect(action)

	var row := UI.hbox(10)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 12.0
	row.offset_right = -12.0
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(row)

	var g := UI.IconGlyph.new()
	g.kind = kind
	g.glyph_px = 38
	g.color = accent
	g.custom_minimum_size = Vector2(44, 0)
	g.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(g)

	var col := UI.vbox(0)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l1 := UI.label(text, UI.FS_H3 - 2, Color("#f2e4c6"))
	l1.add_theme_font_override("font", UI.title_font_spaced())
	l1.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.5))
	l1.add_theme_constant_override("shadow_offset_y", 1)
	l1.clip_text = true
	l1.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(l1)
	if sub != "":
		var l2 := UI.label(sub, UI.FS_TINY, Color(accent, 0.92))
		l2.clip_text = true
		l2.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(l2)
	row.add_child(col)

	var ar := UI._Chevron.new()
	ar.color = Color(accent, 0.7)
	ar.custom_minimum_size = Vector2(11, 20)
	ar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ar)
	UI.attach_press_scale(b)
	UI.attach_ripple(b, Color(accent, 0.26))
	return b


## 三级入口（训练/任务/排行）：实心铜盘 + 标题，各自色相区分，整块都是热区。
## 盘里给图标上自己的颜色，一眼能分出「哪个是练手、哪个是领赏、哪个看名次」。
func _mini_entry(kind: String, text: String, accent: Color,
		action: Callable) -> Control:
	var box := UI.vbox(2)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# medal=false：暗铜圆章贴图压在行动列的暗底上整枚都糊掉了（金边只剩一条灰影），
	# 这里用平涂暗铜 + 金边 + 投影的小铜钮，才能从暗底上「浮」出来。
	# 图标从 32 放大到 40、铜盘 54→64：主页这三枚是随手点的入口，
	# 之前小到在 6.1 寸屏上要靠下面那行小字才认得出（用户点过名「小字冗余」）。
	var b := UI.icon_button(kind, 40, text, 64, accent, false)
	# 圆章必须保持正圆：早前让它 EXPAND_FILL 横向拉满，铜盘被压成横扁的椭圆，
	# 三枚并排看着像三块压扁的铜片。改为居中定尺寸，宽度让给留白。
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.custom_minimum_size = Vector2(64, 64)
	b.pressed.connect(action)
	box.add_child(b)

	# 不再在图标下面挂一行小字：用户对主页的要求是「一眼看懂」，图标本身
	# 已经能读出来（笔＝训练、礼盒＝每日任务、奖杯＝排行榜），多一行小字
	# 反而把三枚圆章压成一列「图标 + 说明」的表格。无障碍靠 tip 兜住。
	return box


## 签到长条：一周七格横排 + 连击天数 + 领取。
## 服务端只在领取时返回 streak，所以打开时格子是中性的，领取后按 streak 回填金色勾。
func _open_checkin() -> void:
	var panel_w := minf(780.0, get_viewport_rect().size.x - 96.0)
	var layer := _overlay(117, panel_w)
	var box: VBoxContainer = layer.get_meta("box")
	box.add_theme_constant_override("separation", 16)

	var head := UI.hbox(12)
	var title := UI.title(Locale.t("checkin.title", {}, "Daily Check-in"), UI.FS_H3, UI.TEXT)
	head.add_child(title)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(gap)
	# 右上角读数：还没签时是「连续签到，奖励递增」的提示，签完换成真实连击天数，
	# 让玩家在长条上直接看到自己到第几天，而不是只靠 toast 一闪而过。
	var streak_label := UI.label("", UI.FS_TINY, Color(UI.GOLD_BRIGHT, 0.92))
	head.add_child(streak_label)
	box.add_child(head)

	var strip := UI.hbox(8)
	strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(strip)
	_paint_checkin_streak(streak_label)
	_fill_checkin_strip(strip, _ck_streak, _ck_today_done)

	var foot := UI.hbox(12)
	foot.alignment = BoxContainer.ALIGNMENT_END
	var close := UI.button(Locale.t("general.close", {}, "Close"))
	close.custom_minimum_size = Vector2(0, UI.touch_min_h(44))
	close.pressed.connect(func() -> void: layer.queue_free())
	foot.add_child(close)
	# 领取键不用铜牌材质：铜底 + 浅金字对比太低，真机上「领取」二字糊在花纹里。
	# 改成和「关闭」同一套深底按钮，只把文字调成亮金做主动作，面板里更干净。
	var claim := UI.button(Locale.t("checkin.claim", {}, "Claim"), UI.FS_SMALL, UI.GOLD_BRIGHT)
	claim.custom_minimum_size = Vector2(150, UI.touch_min_h(44))
	if _ck_today_done:
		claim.text = Locale.t("checkin.claimed", {}, "Claimed today")
		claim.disabled = true
	claim.pressed.connect(func() -> void:
		var res: Dictionary = await _do_checkin(claim)
		var st := int(res.get("streak", 0))
		if st <= 0:
			return
		_ck_streak = st
		_ck_today_done = true
		_paint_checkin_streak(streak_label)
		_fill_checkin_strip(strip, st, true)
		claim.text = Locale.t("checkin.claimed", {}, "Claimed today")
		claim.disabled = true)
	foot.add_child(claim)
	box.add_child(foot)


func _paint_checkin_streak(label: Label) -> void:
	if label == null:
		return
	if _ck_streak <= 0:
		label.text = Locale.t("checkin.hint", {}, "Sign in every day")
		label.add_theme_color_override("font_color", Color(0.66, 0.61, 0.54))
	else:
		label.text = Locale.t("checkin.streak", {"days": str(_ck_streak)},
				"%d days in a row" % _ck_streak)
		label.add_theme_color_override("font_color", UI.GOLD_BRIGHT)


func _fill_checkin_strip(strip: HBoxContainer, streak: int, today_done: bool) -> void:
	for c in strip.get_children():
		c.queue_free()
	for i in 7:
		var done := i < streak
		# 今天 = 连击的下一天；已领过就不再高亮任何格
		var is_today := (i == streak) and not today_done
		strip.add_child(_checkin_cell(i + 1, done, is_today))


func _checkin_cell(day: int, done: bool, is_today: bool) -> Control:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(10)
	if done:
		sb.bg_color = Color(UI.GOLD, 0.13)
	elif is_today:
		sb.bg_color = Color(UI.GOLD, 0.07)
	else:
		sb.bg_color = Color(1, 1, 1, 0.035)
	var bw := 2 if is_today else 1
	sb.border_width_left = bw
	sb.border_width_right = bw
	sb.border_width_top = bw
	sb.border_width_bottom = bw
	if is_today:
		sb.border_color = Color(UI.GOLD_BRIGHT, 0.85)
	elif done:
		sb.border_color = Color(UI.GOLD, 0.50)
	else:
		sb.border_color = Color(1, 1, 1, 0.09)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size = Vector2(72, 118)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var v := UI.vbox(8)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	p.add_child(v)

	var cap := UI.label(Locale.t("checkin.day", {"day": str(day)}, "Day %d" % day),
			UI.FS_TINY, Color(UI.GOLD_BRIGHT, 0.92) if is_today else Color(0.64, 0.59, 0.52))
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(cap)

	# 第 7 天是宝箱，其余是金币；已领的格子在图标位换成一个勾
	var holder := CenterContainer.new()
	holder.custom_minimum_size = Vector2(0, 40)
	v.add_child(holder)
	# 图标一律走 SilkIcon 那套实心青铜剪影（和顶栏礼盒、货币条同一个语汇），
	# 领过的那格直接换成勾，不用再加一层底。
	var g := UI.IconGlyph.new()
	g.kind = "check" if done else ("gift" if day == 7 else "coin")
	g.glyph_px = 30
	g.auto_fill = false
	g.color = UI.GOLD_BRIGHT if done or is_today else Color(UI.GOLD, 0.72)
	g.custom_minimum_size = Vector2(34, 34)
	holder.add_child(g)

	var sub := UI.label(Locale.t("checkin.chest", {}, "Chest") if day == 7 else "",
			UI.FS_TINY, Color(UI.GOLD, 0.85))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.custom_minimum_size = Vector2(0, 14)
	v.add_child(sub)
	return p


func _do_checkin(btn: Button) -> Dictionary:
	if btn != null and btn.disabled:
		return {}
	# 关键：不能在这里同步 disable。按钮在 pressed 回调里被立刻置灰后，
	# 这次触摸的后续事件会落到弹层遮罩上，遮罩把它当成「点了外面」→
	# 领取成功的同时长条自己关掉。deferred 到下一帧再禁用，事件链完整。
	if btn != null:
		btn.set_deferred("disabled", true)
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
			return res
		# 源端区分「普通签到」与「连击含额外奖励」两种提示
		var bonus := int(res.get("bonus", 0))
		if bonus > 0:
			toast(Locale.t("home.checkin_bonus",
					{"streak": str(streak), "gold": str(int(res.get("goldTotal", gold)))},
					"Day %s streak! +%d" % [str(streak), gold]))
		else:
			toast(Locale.t("home.checkin_ok", {"gold": str(gold)}, "Checked in"))
		return res
	if btn != null:
		# 同样用 deferred：否则帧末那次「延迟禁用」会把这里的复原又盖掉
		btn.set_deferred("disabled", false)
	toast(Locale.t("home.checkin_failed", {}, "Check-in failed"))
	return res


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
	var b := UI.icon_button("more", 32, Locale.t("home.more", {}, "More"), 60)
	b.pressed.connect(_show_more_menu)
	return b


## 更多菜单：邀请好友 / 客服 / 法律 / 获取App ｜ 登录或登出 / 删除账号 ｜ 退出游戏。
## 源端是顶栏 PopupMenu，这里用居中面板，窄屏也不会挤出屏幕。
## 「退出」永远在、永远是最底下单独一组：之前它紧跟在「删除账号」后面，
## 未登录时上面只剩一条「登录」，看起来就像这菜单里没有退出。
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
	var account_items: Array = []
	if Api.has_account():
		account_items.append(["i_rank", "home.logout", "Sign out", _do_logout])
		account_items.append(["i_achievements", "home.delete_account", "Delete account", _confirm_delete])
	else:
		account_items.append(["i_rank", "home.login", "Sign in",
				func() -> void: Router.go("account", {"mode": "login"})])
	# 退出游戏：桌面与移动都可用，不藏在设置里，也不跟账号相关的条目混在一起
	var quit_items: Array = [["exit", "game.exit", "Exit", _do_quit]]

	var groups: Array = [items, account_items, quit_items]
	for gi in groups.size():
		if gi > 0:
			box.add_child(UI.hsep(1, UI.HAIRLINE))
		var group: Array = groups[gi]
		for it in group:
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


func _submit_support(message: String, contact: String, layer: Control, btn: Button) -> void:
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


## 通用弹层：页面内 full-rect 容器 + 遮罩 + 居中面板，box 通过 meta 交回调用方填内容
func _overlay(layer_index: int, min_width: float = 340.0,
		ceremonial: bool = false) -> Control:
	var layer := UI.overlay_root(self)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# 遮罩是「点弹层外面就关」的唯一接收者：必须 STOP，且鼠标与触摸都认。
	# 真机实测的两个坑：①只认 InputEventMouseButton，触摸不一定转成鼠标事件；
	# ②下面那个铺满全屏的 CenterContainer 默认 PASS，会把弹层外的点击吃掉，
	# 事件根本传不到遮罩 —— 表现就是「点哪里都关不掉」。
	UI.dismiss_on_tap(dim, layer)
	layer.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# 居中容器只负责布局，设 IGNORE 才能让外面的点击落到遮罩上
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(center)
	var panel := PanelContainer.new()
	# 面板内部空白也不该把弹层关掉
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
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
	var layer := UI.overlay_root(self)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.05, 0.86)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	UI.dismiss_on_tap(dim, layer)
	layer.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(center)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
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
