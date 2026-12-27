## 主菜单：主将 + 主行动 + 系统入口。
##
## 布局按「一屏装完」排：
##   顶栏 46 / 公告 32（可选）/ 主体（吃满剩余）/ 底注 16
## 主体左栏是主将，右栏是行动区。立绘宽高由左栏可用高度反算，锁死 2:3，
## 所以窗口变高只会整体变大，不会把人物裁成竖条；入口网格固定 5 行，
## 剩下的高度交给弹性空白 —— 任何尺寸下页面都不会把底部顶出视口。
extends ScreenBase

const SIDE_W := 396
const GRID_ROW := 44

var _hero_panel: PanelContainer = null
## 主将文字区（立绘旁边那块），整块可点进选将页换将
var _hero_info_box: Control = null
var _hero_shortcut_wired := false
var _art_frame: PanelContainer = null
var _art_tex: TextureRect = null
var _stats_node: Control = null
var _news_more: LinkButton = null
var _hero: HeroData = null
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

	content.add_theme_constant_override("separation", 12)
	content.add_child(_header(narrow))
	if narrow:
		content.add_child(_narrow_body())
	else:
		content.add_child(_wide_body())
	content.add_child(_announcement_bar())
	_load_news()
	# 换周后第一次进主页弹一次「本周试用卡牌」（源端 _checkWeeklyTrial）。
	# 延后一帧：等本帧布局完成再叠弹窗，否则居中面板会按 0 尺寸居中
	_check_weekly_trial.call_deferred()


func _wide_body() -> Control:
	# 宽屏两栏比设计高 720 还高 58px（立绘 616 + 顶栏 + 边距），
	# 直接塞进 VBox 会被裁掉底部统计卡；这里给一层纵向滚动兜住矮屏与横屏手机。
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	var body := UI.hbox(16)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(_stage_panel())
	body.add_child(_action_panel())
	scroll.add_child(body)
	return scroll


func _narrow_body() -> Control:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	var col := UI.vbox(12)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(col)
	col.add_child(_stage_panel(true))
	col.add_child(_action_panel(true))
	return scroll


# ── 顶栏 ───────────────────────────────────────────────────

func _header(narrow: bool) -> Control:
	if narrow:
		return _header_narrow()

	var head := UI.hbox(14)
	head.custom_minimum_size = Vector2(0, 46)

	var brand := UI.vbox(0)
	brand.add_theme_constant_override("separation", 1)
	# 源端首页顶部是「战国卡牌」大字 + 英文副标题两行，之前只放了副标题当主标题
	var t := UI.title(Locale.t("home.title", {}, "Warring States Card"), UI.FS_H2, UI.GOLD)
	t.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.65))
	t.add_theme_constant_override("shadow_offset_x", 2)
	t.add_theme_constant_override("shadow_offset_y", 2)
	# 联机状态点跟在标题右侧（版本号只在 设置 → 关于 里出现）
	var t_row := UI.hbox(8)
	t_row.add_child(t)
	var dot := _status_line()
	if dot != null:
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		t_row.add_child(dot)
	brand.add_child(t_row)
	brand.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brand.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(brand)

	head.add_child(_currency_bar())
	# 顶栏只留：货币 + 账户 + 设置 + 更多（语言/沙盒测试收进设置页，不再堆在首页）
	head.add_child(_account_btn())
	head.add_child(_settings_btn())
	head.add_child(_more_btn())
	return head


func _header_narrow() -> Control:
	var head := UI.vbox(8)
	var r1 := UI.hbox(10)
	var brand := UI.vbox(0)
	brand.add_theme_constant_override("separation", 1)
	brand.add_child(UI.title(Locale.t("home.title", {}, "Warring States Card"), 22, UI.GOLD))
	var narrow_dot := _status_line()
	if narrow_dot != null:
		brand.add_child(narrow_dot)
	brand.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r1.add_child(brand)
	r1.add_child(_settings_btn())
	head.add_child(r1)

	var r2 := UI.hbox(8)
	r2.add_child(_currency_bar())
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r2.add_child(spacer)
	var acc := _account_btn()
	acc.custom_minimum_size = Vector2(110, 44)
	r2.add_child(acc)
	r2.add_child(_more_btn())
	head.add_child(r2)
	return head


func _account_btn() -> Button:
	var account_text := Api.player_name if Api.has_account() and Api.player_name != "" \
			else Locale.t("auth.login", {}, "Login")
	# 顶栏这一排都是轻量控件：账户不要再做成一块大白胶囊
	var b := UI.button(account_text, UI.FS_SMALL)
	b.custom_minimum_size = Vector2(104, 38)
	b.clip_text = true
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.pressed.connect(func() -> void: Router.go("account", {"mode": "login"}))
	return b


## 设置只留齿轮：文字按钮和玩家名挤在一起，看起来像两个输入框
func _settings_btn() -> Button:
	# 齿轮也从字符换成线条图标：字符 ⚙ 走符号回退字体，渲染粗细与线条图标不一致
	var b := UI.icon_button("settings", 20, Locale.t("general.settings", {}, "Settings"))
	b.pressed.connect(func() -> void: Router.go("settings"))
	return b


## 顶栏只留联机状态点。版本号统一收在「设置 → 关于」，首页不再重复显示。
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
func _announcement_bar() -> Control:
	var bar := UI.bare(0)
	bar.name = "AnnouncementBar"
	bar.custom_minimum_size = Vector2(0, 38)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.visible = false
	_announce_bar = bar

	var row := UI.hbox(8)
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_child(row)
	var mark := UI.label("公告", UI.FS_TINY, UI.GOLD_DIM)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(mark)

	_news_label = UI.label("", UI.FS_TINY, UI.TEXT)
	_news_label.clip_text = true
	_news_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_news_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_news_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_news_label)

	_news_more = LinkButton.new()
	_news_more.text = "▸"
	_news_more.focus_mode = Control.FOCUS_NONE
	_news_more.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_news_more.add_theme_font_size_override("font_size", UI.FS_TINY)
	_news_more.add_theme_color_override("font_color", UI.GOLD_DIM)
	_news_more.add_theme_color_override("font_hover_color", UI.GOLD)
	_news_more.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_news_more.pressed.connect(_show_news)
	row.add_child(_news_more)
	return bar


func _currency_bar() -> Control:
	var row := UI.hbox(8)
	_gold_label = UI.label("")
	_gems_label = UI.label("")
	# 系统只有金币 / 钻石两种货币，不显示第三种「尘」
	# 货币不再套胶囊底：一个菱形、一个数字，直接排在顶栏上
	for pair in [[_gold_label, UI.GOLD], [_gems_label, UI.JADE]]:
		var l: Label = pair[0]
		l.add_theme_font_size_override("font_size", UI.FS_BODY)
		l.add_theme_color_override("font_color", pair[1])
		l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
		l.add_theme_constant_override("shadow_offset_x", 1)
		l.add_theme_constant_override("shadow_offset_y", 1)
		l.custom_minimum_size = Vector2(60, 0)
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(l)
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_paint_currency(Meta.gold, Meta.gems, Meta.dust)
	Meta.currency_changed.connect(_paint_currency)
	return row


func _paint_currency(g: int, m: int, d: int) -> void:
	if _gold_label == null:
		return
	_gold_label.text = "◆ %d" % g
	_gems_label.text = "❖ %d" % m


# ── 主将 ───────────────────────────────────────────────────

func _stage_panel(narrow: bool = false) -> Control:
	# 主将区不要底板：立绘、名字、技能直接立在战场图上，整页才是一幅画面
	_hero_panel = UI.bare(0)
	_hero_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hero_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN if narrow else Control.SIZE_EXPAND_FILL

	var col := UI.vbox(10)
	_hero_panel.add_child(col)

	if narrow:
		# 单列：先立绘（按宽度算高），再信息
		col.add_child(_art_frame_new(true))
		_hero_info_box = _hero_info(true)
		col.add_child(_hero_info_box)
	else:
		var row := UI.hbox(20)
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		row.add_child(_art_frame_new(false))
		_hero_info_box = _hero_info(false)
		row.add_child(_hero_info_box)
		col.add_child(row)
	_wire_hero_shortcut()

	col.add_child(UI.hsep(1, UI.HAIRLINE))
	_stats_node = _stats_row()
	col.add_child(_stats_node)

	if not narrow:
		get_viewport().size_changed.connect(_fit_art)
		_fit_art.call_deferred()
	return _hero_panel


## 主将区（立绘 + 文字）点击 → 选将页换将。
##
## 立绘是 PanelContainer、文字区是 VBox，两者内部还有一堆子容器；
## 子容器默认 MOUSE_FILTER_STOP 会把点击吃掉，所以要把它们改成 PASS
## 让事件冒到根节点，由根节点统一处理。内嵌的 BaseButton（如果有）保持原样，
## 它们自己消费点击，不能抢。
func _wire_hero_shortcut() -> void:
	if _hero_shortcut_wired:
		return
	_hero_shortcut_wired = true
	var go := func() -> void: Router.go("hero_select")
	for c in [_art_frame, _hero_info_box]:
		if c is Control:
			_make_clickable(c as Control, go)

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

## 立绘四边羽化：左右上各收 8–12%，底边收 20%，让图没有人造边界。
static var _art_feather: ShaderMaterial = null

func _art_feather_material() -> ShaderMaterial:
	if _art_feather != null:
		return _art_feather
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform float side = 0.085;
uniform float top = 0.10;
uniform float bottom = 0.18;
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	float l = smoothstep(0.0, side, UV.x);
	float r = smoothstep(0.0, side, 1.0 - UV.x);
	float t = smoothstep(0.0, top, UV.y);
	float b = smoothstep(0.0, bottom, 1.0 - UV.y);
	c.a *= l * r * t * b;
	COLOR = c;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	_art_feather = mat
	return mat


func _art_frame_new(narrow: bool) -> Control:
	_art_frame = PanelContainer.new()
	_art_frame.clip_contents = true
	_art_frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_art_frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER if narrow else Control.SIZE_SHRINK_BEGIN
	var tint := UI.class_color(_hero.class_id) if _hero != null else UI.GOLD_DIM
	# 立绘不要方框：一块底板 + 2px 描边正是用户说的「黑框」。
	# 现在人像直接嵌在战场图上，只保留四角金角与下沿渐隐。
	_art_frame.add_theme_stylebox_override("panel", StyleBoxEmpty.new())

	_art_tex = TextureRect.new()
	if _hero != null:
		var tex := Database.hero_texture(_hero.id)
		if tex != null:
			_art_tex.texture = tex
	_art_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	# 窄屏用 contain：帧被压扁时整张立绘等比缩小，不会只剩上半身；
	# 宽屏的帧本身按 2:3 反算，cover 才不会留边。
	_art_tex.stretch_mode = (TextureRect.STRETCH_KEEP_ASPECT_CENTERED if narrow
			else TextureRect.STRETCH_KEEP_ASPECT_COVERED)
	_art_tex.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_art_tex.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# 四边渐隐：立绘自己带浅色雾底，切在战场图上会显出一块「灰板」。
	# 用 shader 把四周 alpha 衰减掉，人像直接融进背景，不再需要任何画框。
	_art_tex.material = _art_feather_material()
	_art_frame.add_child(_art_tex)

	# 只留四角包铜角：有金属细节，但不是框
	var corners := UI.FrameCorners.new()
	corners.tint = UI.GOLD_BRIGHT
	_art_frame.add_child(corners)

	if narrow:
		# 窄屏：限宽不限高，锁 2:3 后水平居中
		_art_frame.custom_minimum_size = Vector2(320, 480)
		get_viewport().size_changed.connect(_fit_art_narrow)
		_fit_art_narrow.call_deferred()
	return _art_frame


## 宽屏：立绘按「视口预算」反算，锁 2:3。
##
## 不能拿面板实测高度来算——立绘一旦撑高面板，下一帧算出来的高度又更大，
## 会把整页顶出视口（用户看到的底部被裁就是这个正反馈）。
func _fit_art() -> void:
	if _art_frame == null:
		return
	var vp := get_viewport_rect().size
	# 上下边距 44 + 顶栏实测 68 + 一处 12 间距 + 底部公告条预留 72
	# （公告条有没有内容要等接口回来才知道，这里按「有」来算：
	#   宁可矮 20px，也不要一有公告就把底部统计卡推进滚动区）
	var budget := vp.y - 44.0 - 81.0 - 12.0 - 72.0
	# 面板内边距 36 + 分隔与间距 26 + 底部 4 个战绩格 86
	var h := clampf(budget - 148.0, 200.0, 560.0)
	var w := h * 2.0 / 3.0
	# 左栏可用宽必须按 ScreenBase 实际给的边距算：带左侧导航栏时左内边距是
	# 「安全距 + 导航栏宽 + 12」≈159，不是 30；再扣栏间距 16、右栏 SIDE_W、
	# 左面板内边距 36、英雄信息列最小宽 280、列间距 24 与滚动条 12。
	var pad_l := 30.0
	var pad_r := 30.0
	if _margin != null:
		pad_l = float(_margin.get_theme_constant("margin_left"))
		pad_r = float(_margin.get_theme_constant("margin_right"))
	# 再留 24px 余量（滚动条 + 字体度量四舍五入）：1280×960 下实测差值 2px
	var left_w: float = vp.x - pad_l - pad_r - 16.0 - float(SIDE_W) - 36.0 - 24.0
	var max_w: float = maxf(160.0, left_w - 280.0 - 24.0)
	if w > max_w:
		w = max_w
		h = w * 1.5
	if absf(_art_frame.custom_minimum_size.x - w) > 1.0 \
			or absf(_art_frame.custom_minimum_size.y - h) > 1.0:
		_art_frame.custom_minimum_size = Vector2(roundf(w), roundf(h))


## 窄屏：宽度上限 340，高度由 2:3 反算；不封顶高度，否则图会被横向裁掉脸
func _fit_art_narrow() -> void:
	if _art_frame == null:
		return
	var vp := get_viewport_rect().size
	var w := clampf(vp.x - 60.0 - 36.0, 200.0, 340.0)
	var h := w * 1.5
	# 竖屏矮窗口：立绘最多占半屏，否则信息区整块被顶到屏幕外
	var max_h := maxf(240.0, vp.y * 0.5)
	if h > max_h:
		h = max_h
		w = h / 1.5
	if absf(_art_frame.custom_minimum_size.x - w) > 1.0 \
			or absf(_art_frame.custom_minimum_size.y - h) > 1.0:
		_art_frame.custom_minimum_size = Vector2(roundf(w), roundf(h))


func _hero_info(narrow_info: bool = false) -> Control:
	var info := UI.vbox(5)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if _hero == null:
		info.add_child(UI.label("no hero data", UI.FS_BODY, UI.TEXT_DIM))
		return info

	var name_row := UI.hbox(10)
	var hero_name := UI.title(Locale.hero_name(_hero), UI.FS_DISPLAY, UI.TEXT)
	name_row.add_child(hero_name)
	name_row.add_child(_stretch())
	# 立绘和这块文字整块可点进选将页，得有个看得见的入口，
	# 否则玩家不会知道主将卡能点（这一版之前点了没反应）。
	var switch_hint := UI.label(Locale.t("home.switch_hero", {}, "Change") + " ›",
			UI.FS_TINY, UI.GOLD_DIM)
	UI.set_tip(switch_hint, Locale.t("home.switch_hero", {}, "Change"))
	switch_hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_row.add_child(switch_hint)
	var hp := UI.label("⛨ %d" % _hero.health, UI.FS_SMALL, UI.BLOOD)
	UI.set_tip(hp, Locale.t("hero_stats.health", {}, "Health"))
	hp.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_row.add_child(hp)
	info.add_child(name_row)

	info.add_child(UI.label("%s   ·   %s" % [Locale.class_name_of(_hero.class_id),
			Locale.hero_kingdom(_hero)], UI.FS_SMALL, UI.TEXT_DIM))

	# 英雄技能：不要底，标题/技能名/描述三行直接排
	var skill := UI.bare(0)
	var sv := UI.vbox(2)
	skill.add_child(sv)
	sv.add_child(UI.label(Locale.t("hero_select.hero_power", {}, "Hero Power"),
			UI.FS_TINY, UI.GOLD))
	sv.add_child(UI.title(Locale.hero_power_name(_hero), UI.FS_H3, UI.GOLD))
	var desc := UI.multiline_label(Locale.hero_power_desc(_hero), UI.FS_SMALL, UI.TEXT)
	# 宽屏的 info 宽由父级 HBox 定（宽度本身又依赖内容），不给下限会被压成一字一行
	desc.custom_minimum_size = Vector2(280 if not narrow_info else 0, 0)
	sv.add_child(desc)
	info.add_child(skill)

	info.add_child(_rank_card())

	var flavor_text := TextSanitizer.clean(
			Locale.t("hero.%s.flavor" % _hero.id, {}, _hero.flavor))
	if flavor_text != "":
		var quote := UI.multiline_label("“" + flavor_text + "”", UI.FS_SMALL, UI.TEXT_DIM)
		quote.custom_minimum_size = Vector2(280 if not narrow_info else 0, 0)
		info.add_child(quote)

	var recent := _recent_card()
	if recent != null:
		info.add_child(recent)

	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(gap)
	return info


## 段位卡：段位名 + 距下一段位的进度条
func _rank_card() -> Control:
	var p := UI.bare(0)
	var v := UI.vbox(4)
	p.add_child(v)
	var head := UI.hbox(10)
	head.add_child(UI.label(Locale.t("home.rank", {}, "Rank"), UI.FS_TINY, UI.GOLD))
	var name_l := UI.label(_rank_text(), UI.FS_SMALL, UI.TEXT)
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name_l)
	v.add_child(head)

	var cur: Dictionary = Meta.current_rank()
	var cur_min := int(cur.get("min", 0))
	var delta: int = Meta.rank_next_delta()
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(0, 8)
	# 主题给 ProgressBar 的默认最小高度是 24，必须连样式一起换掉才压得下去
	var bar_bg := UI.stylebox(Color(0.78, 0.80, 0.84, 0.16), 3, Color(0, 0, 0, 0), 0, 0)
	bar_bg.content_margin_top = 0
	bar_bg.content_margin_bottom = 0
	bar.add_theme_stylebox_override("background", bar_bg)
	var bar_fill := UI.stylebox(UI.GOLD_DIM, 4, Color(0, 0, 0, 0), 0, 0)
	bar_fill.content_margin_top = 0
	bar_fill.content_margin_bottom = 0
	bar.add_theme_stylebox_override("fill", bar_fill)
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.step = 0.01
	if delta <= 0:
		bar.value = 1.0
	else:
		var span: int = max(1, (Meta.rating + delta) - cur_min)
		bar.value = clamp(float(Meta.rating - cur_min) / float(span), 0.0, 1.0)
	v.add_child(bar)

	var hint := Locale.t("home.rank_capped", {}, "Top rank reached") if delta <= 0 \
			else Locale.t("home.rank_next", {"points": str(delta)}, "%d points to the next rank")
	v.add_child(UI.label(hint, UI.FS_TINY, UI.TEXT_DIM))
	return p


## 最近对局：最多 2 条；没打过就不占地方
func _recent_card() -> Control:
	var items: Array = Meta.history
	if items.is_empty():
		return null
	var p := UI.bare(0)
	var v := UI.vbox(1)
	p.add_child(v)
	var head := UI.hbox(8)
	head.add_child(UI.label(Locale.t("home.recent_matches", {}, "Recent matches"),
			UI.FS_TINY, UI.GOLD))
	head.add_child(_stretch())
	v.add_child(head)

	for i in mini(1, items.size()):
		var rec: Dictionary = items[i]
		var won := bool(rec.get("won", false))
		var row := UI.hbox(8)
		var dot := ColorRect.new()
		dot.color = UI.OK_GREEN if won else UI.BLOOD
		dot.custom_minimum_size = Vector2(3, 12)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(dot)
		var hero := Database.hero(str(rec.get("hero", "")))
		var hero_name := Locale.hero_name(hero) if hero != null else "—"
		var name_l := UI.label(hero_name, UI.FS_TINY, UI.TEXT if won else UI.TEXT_DIM)
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_l)
		var change := int(rec.get("change", 0))
		var change_l := UI.label("%+d" % change, UI.FS_TINY,
				UI.OK_GREEN if change >= 0 else UI.BLOOD)
		change_l.custom_minimum_size = Vector2(44, 0)
		change_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(change_l)
		v.add_child(row)
	return p


func _stretch() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## 战绩：4 个数值格（大字数字，视觉重量足），沿用统计页的同款 chip
func _stats_row() -> Control:
	var row := UI.hbox(0)
	var matches := int(Meta.stats.get("totalMatches", 0))
	var wins := int(Meta.stats.get("winCount", 0))
	var rate := Meta.win_rate_percent()
	var cells := [
		[str(matches), Locale.t("game.matches", {}, "Matches")],
		[str(wins), Locale.t("game.wins", {}, "Wins")],
		["%.0f%%" % rate, Locale.t("game.win_rate", {}, "Win rate")],
		[str(Meta.best_streak), Locale.t("game.streak", {}, "Streak")],
	]
	for i in cells.size():
		if i > 0:
			var sep := ColorRect.new()
			sep.color = Color(0.80, 0.82, 0.86, 0.16)
			sep.custom_minimum_size = Vector2(1, 24)
			sep.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(sep)
		# 一行一格的「数字 + 小标签」，没有格子框，靠竖细线分组
		var cell := UI.hbox(8)
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.alignment = BoxContainer.ALIGNMENT_CENTER
		var num := UI.label(cells[i][0], UI.FS_DISPLAY, UI.TEXT)
		num.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
		num.add_theme_constant_override("shadow_offset_x", 1)
		num.add_theme_constant_override("shadow_offset_y", 1)
		num.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		cell.add_child(num)
		var cap := UI.label(cells[i][1], UI.FS_TINY, UI.TEXT_DIM)
		cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		cell.add_child(cap)
		row.add_child(cell)
	return row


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
	# 行动区同样无底：按钮和入口自己就是画面，不需要再套一层框
	var p := UI.bare(0)
	if not narrow:
		p.custom_minimum_size = Vector2(SIDE_W, 0)
		p.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var v := UI.vbox(10)
	p.add_child(v)

	# 主行动：全站统一的主按钮/玉色强调按钮，保证按下、悬停反馈和样式一致
	var battle := UI.primary_button(Locale.t("home.btn_battle", {}, "Battle"))
	battle.custom_minimum_size = Vector2(0, 68)
	battle.pressed.connect(func() -> void: Router.go("hero_select"))
	v.add_child(battle)

	var online := UI.accent_button(
			Locale.t("home.pk", {}, "PK").replace("⚔", "").strip_edges(),
			"crimson", UI.FS_H3)
	online.custom_minimum_size = Vector2(0, 56)
	online.pressed.connect(func() -> void: Router.go("hero_select", {"mode": "online"}))
	v.add_child(online)

	v.add_child(UI.vspace(6))

	# 次级入口：2 列 × 5 行，等高，图标走 IconPainter 矢量线条
	var grid := GridContainer.new()
	grid.columns = 2 if not narrow else 1
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 0)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# 首页只留「今天要做什么」的六个入口：对战 / PK / 冒险 / 训练 / 每日任务 / 排行榜。
	# 卡组编辑归「卡牌库」、交易记录与战令归「商店」、统计归「成就」，不在首页重复出现。
	for entry in [
		["adventure", "i_adventure", "home.btn_adventure", "Adventure"],
		["training", "i_training", "home.btn_training", "Training"],
		["quests", "i_quests", "home.btn_quests", "Quests"],
		["rank", "i_rank", "home.btn_leaderboard", "Ranked"],
	]:
		var screen: String = entry[0]
		var row := UI.menu_row(entry[1], Locale.t(entry[2], {}, entry[3]), UI.FS_SMALL)
		row.custom_minimum_size = Vector2(0, GRID_ROW)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.pressed.connect(func() -> void: Router.go(screen))
		grid.add_child(row)
	v.add_child(grid)

	# 战令进度：右栏空档的合理填充——数据现成（bp_level/bp_xp），不放营销内容
	var bp_row := _bp_progress_row()
	if bp_row != null:
		v.add_child(bp_row)

	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gap.custom_minimum_size = Vector2(0, 4)
	v.add_child(gap)

	v.add_child(_checkin_row())
	var guest := _guest_row()
	if guest != null:
		v.add_child(guest)
	return p


## 每日任务：一行摘要（明细在任务页），点击进入
## 战令进度迷你行：等级 + 薄进度条（xp/下一级），点击进战令页。
## 右栏「更多」下方此前是一片空档，底部签到孤悬——用既有数据填实。
func _bp_progress_row() -> Control:
	var row := UI.hbox(8)
	var lb := UI.label(Locale.t("home.bp_line", {"level": str(Meta.bp_level)},
			"Battle Pass · Lv %s" % Meta.bp_level), UI.FS_SMALL, UI.TEXT_DIM)
	lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lb)
	var xp := Meta.bp_xp
	var need := maxi(1, Meta.bp_xp_to_next())
	var num := UI.label("%d/%d" % [xp, need], UI.FS_SMALL, UI.GOLD_DIM)
	row.add_child(num)
	var wrap := UI.vbox(4)
	wrap.add_child(row)
	var bar_bg := ColorRect.new()
	bar_bg.color = Color(0.78, 0.80, 0.84, 0.16)
	bar_bg.custom_minimum_size = Vector2(0, 3)
	wrap.add_child(bar_bg)
	var fill := ColorRect.new()
	fill.color = Color(UI.GOLD, 0.85)
	fill.custom_minimum_size = Vector2(0, 3)
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fill.size_flags_stretch_ratio = clampf(float(xp) / float(need), 0.0, 1.0)
	bar_bg.add_child(fill)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.connect("gui_input", func(_e: InputEvent) -> void: Router.go("battle_pass"))
	return wrap

func _checkin_row() -> Control:
	var row := UI.hbox(10)
	row.custom_minimum_size = Vector2(0, 40)
	var lb := UI.label(Locale.t("home.checkin_tip", {}, "Check in daily for gold"),
			UI.FS_TINY, UI.TEXT_DIM)
	lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lb.clip_text = true
	row.add_child(lb)
	var btn := UI.pill_button(Locale.t("home.btn_checkin", {}, "Check in"), UI.FS_TINY)
	btn.custom_minimum_size = Vector2(92, UI.touch_min_h(38))
	btn.pressed.connect(func() -> void: _do_checkin(btn))
	row.add_child(btn)
	return row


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
		btn.text = Locale.t("home.checkin_done", {"streak": str(streak)}, "Checked in")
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
	var b := UI.icon_button("more", 20, Locale.t("home.more", {}, "More"))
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
