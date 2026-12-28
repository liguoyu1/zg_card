## 启动屏：水墨底 + 落印动画 + 环形进度，进度取自真实加载步骤（见 BootLoader）。
##
## 为什么不用 ScreenBase：这里要的是满屏自绘的水墨与印章，不要统一的背景/边距/标题栏。
## 进度、阶段名、细项（如「兵书 132/196」）都由 BootLoader 提供，界面不编数字。
extends Control

var _ink: BootInk
var _icon: TextureRect
var _bar: BootBar
var _pct: Label
var _stage: Label
var _retry_btn: Button
var _tagline: Label
var _version: Label
var _loader: BootLoader
var _leaving := false


func _ready() -> void:
	# 启动即预热广告：Android 立刻初始化 AdMob SDK 并预载插屏（不要等第一次点击才 init）
	AdService.warmup()
	AdService.debug_selftest_if_requested()
	theme = UI.theme()
	UI.apply_base_size(get_window(), true)
	get_window().size_changed.connect(func() -> void: UI.apply_base_size(get_window(), true))
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_ink = BootInk.new()
	_ink.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ink.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_ink)

	_build_center()
	_loader = BootLoader.new()
	set_process(true)
	# Web：HTML 外壳那层下载进度必须立刻交棒。
	# 它原本靠 MutationObserver 等 #status 从 DOM 消失，但 Godot 4.7 只是隐藏它，
	# 结果外壳一直盖在画布上，用户看到的就是停在「正在调兵遣将」。
	if OS.has_feature("web"):
		JavaScriptBridge.eval("if (window.mfBootDone) window.mfBootDone();", true)


func _build_center() -> void:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.custom_minimum_size = Vector2(460, 0)
	center.add_child(col)

	# 开屏顶部只放应用图标：环形进度已经去掉，进度统一交给下面那条横杆
	_icon = TextureRect.new()
	_icon.texture = load("res://icon.png")
	_icon.custom_minimum_size = Vector2(176, 176)
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon.resized.connect(func() -> void: _icon.pivot_offset = _icon.size * 0.5)
	col.add_child(_icon)

	var title := UI.title(Locale.t("splash.title", {}, "Warring States"), UI.FS_H1, UI.TEXT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)

	col.add_child(UI.vspace(10))

	_stage = UI.label(Locale.t("splash.stage_theme", {}, "Preparing"), UI.FS_BODY,
			UI.GOLD_DIM, HORIZONTAL_ALIGNMENT_CENTER)
	col.add_child(_stage)

	_bar = BootBar.new()
	_bar.custom_minimum_size = Vector2(360, 6)
	_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_bar)

	# 百分比与细项（如「点校兵书 24/196」）合成一行，数字全部来自 BootLoader
	_pct = UI.label("0%", UI.FS_TINY, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER)
	col.add_child(_pct)

	# 加载失败时的重试按钮（默认隐藏）。之前失败就是红字停死，只能刷新整页。
	_retry_btn = UI.button(Locale.t("general.retry", {}, "Retry"), UI.FS_BODY)
	_retry_btn.custom_minimum_size = Vector2(160, 44)
	_retry_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_retry_btn.visible = false
	_retry_btn.pressed.connect(_on_retry)
	col.add_child(_retry_btn)

	col.add_child(UI.vspace(20))

	_tagline = UI.label(Locale.t("splash.tagline", {}, "All warfare is based on deception."),
			UI.FS_SMALL, Color(UI.TEXT_DIM, 0.7), HORIZONTAL_ALIGNMENT_CENTER)
	col.add_child(_tagline)

	_version = UI.label("v%s" % AppConfig.GAME_VERSION, UI.FS_TINY, Color(UI.TEXT_DIM, 0.45),
			HORIZONTAL_ALIGNMENT_CENTER)
	_version.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_version.offset_top = -34
	_version.offset_bottom = -14
	add_child(_version)


func _process(delta: float) -> void:
	if _loader == null:
		return
	_loader.step(delta)

	var p := _loader.progress()
	_bar.value = p
	_stage.text = Locale.t(_loader.stage_key(), {}, "Loading")
	var d := _loader.detail()
	_pct.text = ("%d%%  ·  %s" % [int(round(p * 100.0)), d]) if d != "" \
			else "%d%%" % int(round(p * 100.0))

	if _loader.failed() != "":
		_stage.text = _loader.failed()
		_stage.add_theme_color_override("font_color", UI.BLOOD)
		_retry_btn.visible = true
		set_process(false)
		return

	if _loader.is_done() and p >= 0.999 and not _leaving:
		_leaving = true
		_finish()


func _on_retry() -> void:
	if _loader == null:
		return
	_loader.retry()
	_retry_btn.visible = false
	set_process(true)


func _finish() -> void:
	_stage.text = Locale.t("splash.stage_ready", {}, "Ready")
	# 落印的最后一压：微微回弹后再走
	var tw := create_tween()
	tw.tween_property(_icon, "scale", Vector2.ONE, 0.16).from(Vector2(1.05, 1.05))
	await get_tree().create_timer(0.42).timeout
	# 后台登录并行进行，不等它：不可达就当离线玩
	_connect_backend()
	var target := _debug_screen()
	if target == "":
		# 从支付页跳回来：URL 上的 status 是 Xsolla 亲手写的最强证据，
		# 优先认它；存档里的时间戳只作兜底（参数被代理或浏览器吞掉时）。
		# 两种情况下都要把玩家送回商店页去结算，而不是丢在主页
		# 让他自己再点一次商店——玩家心里想的是「我刚付完钱」。
		var ret := _payment_return()
		if not ret.is_empty():
			SaveData.set_payment_return(ret)
			target = "shop"
		elif not SaveData.pending_payment().is_empty():
			target = "shop"
	if target == "":
		Router.go("menu")
	elif target == "battle":
		Router.go("battle", {"online": false, "no_mulligan": true})
	else:
		Router.go(target)


## 调试入口：?screen=battle 直接进对应界面（本机验收用）
## 桌面本机验收同样支持：启动时设环境变量 DSH_START_SCREEN=battle 即可直达对应界面。
func _debug_screen() -> String:
	var env_screen := OS.get_environment("DSH_START_SCREEN")
	if env_screen != "":
		return env_screen
	if not OS.has_feature("web"):
		return ""
	var q := str(JavaScriptBridge.eval("window.location.search", true))
	if not q.contains("screen="):
		return ""
	var scene_name := q.get_slice("screen=", 1).get_slice("&", 0)
	if scene_name == "boot":
		return ""
	return scene_name


## Xsolla 付完款跳回来时，URL 上会带 user_id / status / invoice_id。
##
## Web 上点「购买」是整页跳去 Xsolla，付完再跳回来——这一次重载把内存里的
## 东西全丢了，玩家看到的是一个刚启动的游戏，会以为「支付没生效还给我刷新了」。
## 老版本 Flutter 怎么化解的：重载后第一时间认这个 status，直接切到商店页
## 再确认到账，玩家感知就是「点购买 → 付钱 → 回到商店 → 看到钻石」。
##
## 这里照同一套来：读到 status 就记下来并抹掉地址栏参数，
## 避免刷新页面时重复弹一次支付结果。
func _payment_return() -> Dictionary:
	if not OS.has_feature("web"):
		return {}
	var q := str(JavaScriptBridge.eval("window.location.search", true))
	if not q.contains("status="):
		return {}
	var status := q.get_slice("status=", 1).get_slice("&", 0)
	if status.is_empty():
		return {}
	JavaScriptBridge.eval(
		"window.history.replaceState({}, '', window.location.pathname);", true)
	var invoice := ""
	var user := ""
	if q.contains("invoice_id="):
		invoice = q.get_slice("invoice_id=", 1).get_slice("&", 0)
	if q.contains("user_id="):
		user = q.get_slice("user_id=", 1).get_slice("&", 0)
	return {"status": status, "invoice": invoice, "user": user}

func _connect_backend() -> void:
	var ok: bool = await Api.ensure_account()
	if not ok:
		print("[net] 后台不可达，按离线模式启动")
		# 离线也要放行落盘，否则新装的玩家这一局白打
		Meta.mark_boot_settled()
		return
	await Cloud.restore_if_fresh()
	# 不论拉到没拉到，启动流程到此为止：之后允许把本地状态写进 meta.json
	Meta.mark_boot_settled()
	# 云存档里的 gold/gems 是客户端自己上传的旧值，不是账本。
	# 登录成功后一律再拉一次 players 表的权威余额覆盖，
	# 否则本地和后台会长期各报各的数（实测差 1874 金 / 189 钻）。
	var bal: Dictionary = await Api.balance()
	if bal.has("gems") and bal.has("gold"):
		Meta.align_balance_from_server(int(bal.get("gems", 0)), int(bal.get("gold", 0)))
	Cloud.activate()
	print("[net] 已连接正式后台：id=%s name=%s" % [Api.player_id, Api.player_name])


# ── 水墨底 ─────────────────────────────────────────────────

class BootInk:
	extends Control

	const INK := Color("#080c13")

	var _t := 0.0
	var _blots: Array = []
	var _grain: Array = []
	var _mat: ShaderMaterial = null

	const SHADER := """
shader_type canvas_item;
uniform float t = 0.0;
uniform vec3 ink = vec3(0.031, 0.047, 0.075);
uniform vec3 blot = vec3(0.11, 0.14, 0.2);
uniform vec4 c0 = vec4(0.25, 0.30, 0.45, 1.0);
uniform vec4 c1 = vec4(0.75, 0.60, 0.35, 1.0);
uniform vec4 c2 = vec4(0.45, 0.70, 0.55, 1.0);
uniform vec4 c3 = vec4(0.60, 0.45, 0.70, 1.0);
uniform vec4 c4 = vec4(0.85, 0.78, 0.55, 1.0);
void fragment() {
	vec2 p = UV;
	float a = 0.0;
	// 5 团平滑径向墨晕（片元级插值，彻底无同心圆阶梯）
	vec2 q0 = c0.xy + vec2(sin(t * 0.11), cos(t * 0.09) * 0.6) * c0.z;
	vec2 q1 = c1.xy + vec2(sin(t * 0.11 + 1.7), cos(t * 0.09 + 1.3) * 0.6) * c1.z;
	vec2 q2 = c2.xy + vec2(sin(t * 0.11 + 3.1), cos(t * 0.09 + 2.6) * 0.6) * c2.z;
	vec2 q3 = c3.xy + vec2(sin(t * 0.11 + 4.4), cos(t * 0.09 + 0.7) * 0.6) * c3.z;
	vec2 q4 = c4.xy + vec2(sin(t * 0.11 + 5.2), cos(t * 0.09 + 4.1) * 0.6) * c4.z;
	for (int i = 0; i < 5; i++) {
		vec2 q = i == 0 ? q0 : (i == 1 ? q1 : (i == 2 ? q2 : (i == 3 ? q3 : q4)));
		float r = i == 0 ? c0.w : (i == 1 ? c1.w : (i == 2 ? c2.w : (i == 3 ? c3.w : c4.w)));
		float d = length((p - q) / vec2(r, r * 0.72));
		float glow = (1.0 - smoothstep(0.0, 1.0, d));
		a += glow * glow * 0.085;
	}
	// 上下柔和压暗（连续插值，不再 10 段硬条）
	float top = smoothstep(0.16, 0.0, p.y) * 0.30;
	float bottom = smoothstep(0.84, 1.0, p.y) * 0.30;
	COLOR = vec4(mix(ink, blot, a), clamp(a * 1.4 + top + bottom, 0.0, 1.0));
}
"""

	func _ready() -> void:
		set_process(true)
		_rebuild()
		var sh := Shader.new()
		sh.code = SHADER
		_mat = ShaderMaterial.new()
		_mat.shader = sh
		material = _mat

	func _rebuild() -> void:
		_blots.clear()
		_grain.clear()
		var rng := Rng.new(4112026)
		for i in 140:
			_grain.append({
				"pos": Vector2(rng.next_float(), rng.next_float()),
				"a": 0.015 + rng.next_float() * 0.035,
				"ph": rng.next_float() * TAU,
			})

	func _process(delta: float) -> void:
		_t += delta
		if _mat != null:
			_mat.set_shader_parameter("t", _t)
		queue_redraw()

	func _draw() -> void:
		var size := get_rect().size
		if size.x < 8.0:
			return
		draw_rect(Rect2(Vector2.ZERO, size), INK)
		# 宣纸颗粒（静态点，不参与渐变）
		for g in _grain:
			var a: float = g["a"] * (0.6 + 0.4 * sin(_t * 0.8 + g["ph"]))
			draw_circle(Vector2(g["pos"].x * size.x, g["pos"].y * size.y), 0.9,
					Color(0.85, 0.8, 0.68, a))

# ── 进度横条：底槽 + 金色填充，圆角 3 ──────────────────────

class BootBar:
	extends Control

	var value := 0.0
	var _track: StyleBoxFlat = null
	var _fill: StyleBoxFlat = null

	func _ready() -> void:
		_track = StyleBoxFlat.new()
		_track.bg_color = Color("#141b28")
		_track.set_corner_radius_all(3)
		_track.set_border_width_all(1)
		_track.border_color = UI.LINE
		_fill = StyleBoxFlat.new()
		_fill.bg_color = UI.GOLD
		_fill.set_corner_radius_all(3)
		set_process(true)

	func _process(_delta: float) -> void:
		queue_redraw()

	func _draw() -> void:
		if _track == null:
			return
		draw_style_box(_track, Rect2(Vector2.ZERO, size))
		var w := size.x * clampf(value, 0.0, 1.0)
		if w >= 4.0:
			draw_style_box(_fill, Rect2(0, 0, w, size.y))
