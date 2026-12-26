## 广告封装（对齐源端 `AdService` / `ad_service_admob.dart` / `ad_service_web.dart`）。
##
## 源端两个平台两套实现，这里一一对应：
##   · iOS        → AdMob（ios_native/AdMobBridge.m，文件 IPC，真 SDK）
##   · Web        → Adsterra Smart Link（外壳注入的全局钩子，JavaScriptBridge 调）
##   · Android    → AdMob（play-services-ads，走 Android 插件层，见 docs/ads.md）
##
## 三端共用一条铁律，和源端一致：**只有广告真的播完（拿到 reward 回调 / 成功打开
## 智能链接并满足最短展示时长）才发奖**，没播成一律 `game.ad_failed`，绝不「点了就发」。
##
## 广告位与源端常量对齐（`AdMobAdUnits` / Adsterra zone）：
##   插屏（对局开始前）  iOS 8065702867   Android 5061457541（新 Interstitial 位；旧 high 为 Native）
##   激励（战后翻倍）    iOS 6764152533   Android 9793640552
##   Web 激励            Adsterra zone 30760816
class_name AdService
extends RefCounted

const StoreKitBridge = preload("res://scripts/net/storekit_bridge.gd")

## 广告位（源端 AdPlacement）
const PLACEMENT_GOLD_BONUS := "ad_gold_bonus"
const PLACEMENT_INTERSTITIAL := "ad_interstitial"

## iOS 文件 IPC 目录（与 AdMobBridge.m 的 kWSAdDir 必须一致）
const IOS_DIR_NAME := "zg_ads"
## Web 端最短展示时长：智能链接没有完播回调，用时长保护避免误触秒关
const WEB_MIN_SECONDS := 5.0
## 【RK-08 / 版本硬门禁】Web 激励视频发奖开关。
## 智能链接「打开链接+等 5s」没有平台完播凭证，伪造 window 钩子即可白拿
## 奖励（广告主 eCPM 是真金白银）。在广告平台 S2S 回调/服务端凭证校验
## 落地之前，Web 激励一律不发奖（结果上报 no_verify，报表可观测）。
const WEB_REWARDED_ENABLED := false
## 等待 SDK 回调的上限（含加载时间）
const AD_TIMEOUT_SEC := 90.0
const POLL_STEP := 0.25

static var _seq := 0

## 结果页离开时的插屏：至少间隔 90 秒才再放一次，避免每次结算都弹。
const INTERSTITIAL_COOLDOWN_SEC := 90.0
static var _last_interstitial_msec := -1000000
## 调试预览：macOS/Windows/Linux 桌面没有 AdMob SDK。只在 DEBUG 构建且环境变量
## DSH_AD_TEST=1 时启用「测试广告」浮层（明确标注 TEST AD），用来演练/验收广告
## 交互与发奖链路；正式构建、未设环境变量时永远不出现，不会冒充真实广告。
static func preview_enabled() -> bool:
	if OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("web"):
		return false
	return OS.is_debug_build() and OS.get_environment("DSH_AD_TEST") == "1"

## 当前能否提供「看广告得奖励」：真机原生广告可用，或桌面调试开了测试广告预览。
static func can_reward() -> bool:
	return available() or preview_enabled()

## 当前能否展示插屏：Android / iOS 原生，或桌面调试预览。Web 保留原产品口径不主动弹。
static func interstitial_capable() -> bool:
	return OS.has_feature("android") or OS.has_feature("ios") or preview_enabled()

## 启动时调用一次：Android 立即初始化 AdMob SDK 并预载插屏（修复以前首次点击必失败）。
## iOS 由原生 AdMobBridge 自己在启动后 1.2s 初始化；Web/桌面 no-op。
static func warmup() -> void:
	if OS.has_feature("android"):
		var cls := _android_class()
		if cls != null:
			cls.call("init")
	elif OS.has_feature("ios"):
		preload_interstitial()


## 这台设备/这个渠道有没有可用的广告位
static func available() -> bool:
	if OS.has_feature("ios"):
		return _ios_dir() != ""
	if OS.has_feature("web"):
		return _web_has("__adOpenSmartLink")
	if OS.has_feature("android"):
		return _android_class() != null
	return false


## 展示激励视频。返回 true 才能发奖（调用方必须 await）。
static func show_rewarded(placement: String = PLACEMENT_GOLD_BONUS) -> bool:
	# 每一次广告触发都上报结果。
	#
	# 服务端 /api/ad-event 本来就在，只是客户端从没调过 —— 广告收益为 0 时
	# 后台分不清是「没流量」还是「根本没展示」，只能瞎猜。上报后能直接看
	# 位置 × 结果的分布，拦截率、无填充率一目了然。
	var ok := false
	_last_outcome = ""
	if OS.has_feature("ios"):
		ok = await _ios_show("rewarded")
	elif OS.has_feature("web"):
		ok = await _web_rewarded(placement)
	elif OS.has_feature("android"):
		ok = await _android_show("rewarded")
	elif preview_enabled():
		ok = await _preview_show("rewarded")
		return ok   # 预览不写广告报表，避免假数据污染 /api/ad-event 统计
	# 口径与 Flutter 版一致（ad_service_web.dart:65-99）：
	# opened / blocked / no_hook / adblocked 四态。
	# 以前写的是 shown / unavailable 两态，和 Flutter 的数据混在同一张表里
	# 却分不到一组，/api/ad-stats 报表被撕成两半，也分不清「被拦截」「没钩子」。
	var outcome := _last_outcome if _last_outcome != "" else ("opened" if ok else "blocked")
	_report(placement, outcome)
	return ok

## Web 侧最近一次失败的原因（供四态上报用）；空串表示平台没给细分原因
static var _last_outcome := ""

## 广告结果上报。静默失败：埋点不能影响发奖链路。
static func _report(placement: String, outcome: String) -> void:
	var loop: MainLoop = Engine.get_main_loop()
	if loop == null:
		return
	var api: Node = (loop as SceneTree).root.get_node_or_null("Api")
	if api == null:
		return
	api.post("/api/ad-event", {
		"platform": _platform_name(),
		"placement": placement,
		"outcome": outcome,
		"deviceId": str(api.device_id),
	})

static func _platform_name() -> String:
	if OS.has_feature("web"):
		return "godot_web"
	if OS.has_feature("ios"):
		return "godot_ios"
	if OS.has_feature("android"):
		return "godot_android"
	return "godot_desktop"


## 局间插屏。源端在对局开始/结束时调用 gameplayStart / gameplayStop 标记会话，
## 这里保留同名入口（AdMob 靠自身的展示频率控制，不做额外节流）。
static func gameplay_start() -> void:
	pass


static func gameplay_stop() -> void:
	pass


static func show_interstitial() -> void:
	if OS.has_feature("ios"):
		await _ios_show("interstitial")
	elif OS.has_feature("web"):
		_web_call("__adTriggerInterstitial")
	elif OS.has_feature("android"):
		await _android_show("interstitial")
	elif preview_enabled():
		await _preview_show("interstitial")


## 结算页「离开时」的插屏：带冷却，失败/不可用/被冷却直接放行，不挡玩家操作。
## 只在 Android / iOS 原生或桌面调试预览生效；Web 维持不主动弹的既有产品口径。
static func show_result_interstitial() -> void:
	if not interstitial_capable():
		return
	var now := Time.get_ticks_msec()
	if now - _last_interstitial_msec < int(INTERSTITIAL_COOLDOWN_SEC * 1000.0):
		return
	_last_interstitial_msec = now
	await show_interstitial()


## 启动时预载插屏（源端 `_preloadInterstitial()`），失败不影响游戏启动
static func preload_interstitial() -> void:
	if OS.has_feature("ios"):
		var dir := _ios_dir()
		if dir == "":
			return
		_write_json(dir.path_join("req.json"), {
			"op": "preload_interstitial", "seq": _next_seq(),
		})


# ────────────────────────────── iOS：AdMob 文件 IPC ──────────────────────────────

static func _ios_dir() -> String:
	var user_dir := ""
	if ProjectSettings.has_method("globalize_path"):
		user_dir = str(ProjectSettings.globalize_path("user://"))
	var root := StoreKitBridge.container_root(user_dir)
	if root == "":
		return ""
	var dir := root + "/Documents/" + IOS_DIR_NAME
	if not DirAccess.dir_exists_absolute(dir):
		var err := DirAccess.make_dir_recursive_absolute(dir)
		if err != OK and not DirAccess.dir_exists_absolute(dir):
			return ""
	return dir


static func _ios_show(op: String) -> bool:
	var dir := _ios_dir()
	if dir == "":
		return false
	var seq := _next_seq()
	DirAccess.remove_absolute(dir.path_join("res.json"))
	if not _write_json(dir.path_join("req.json"), {"op": op, "seq": seq}):
		return false

	var waited := 0.0
	while waited < AD_TIMEOUT_SEC:
		await Engine.get_main_loop().create_timer(POLL_STEP).timeout
		waited += POLL_STEP
		var res := _read_json(dir.path_join("res.json"))
		if res.is_empty() or int(res.get("seq", -1)) != seq:
			continue
		DirAccess.remove_absolute(dir.path_join("res.json"))
		var status := str(res.get("status", "failed"))
		if op == "interstitial":
			# 插屏只要弹出来过就算完成，关闭即回 closed
			return status == "closed"
		# 激励：只有 reward 回调到的 rewarded 才发奖；skipped = 没看完
		return status == "rewarded"
	return false


# ────────────────────────────── Web：Adsterra 智能链接 ──────────────────────────────

static func _web_has(name: String) -> bool:
	if not OS.has_feature("web"):
		return false
	var v: Variant = JavaScriptBridge.eval(
		"(typeof window.%s === 'function')" % name, true)
	return v != null and bool(v)


static func _web_call(name: String) -> bool:
	var v: Variant = JavaScriptBridge.eval("window.%s()" % name, true)
	return v != null and bool(v)


static func _web_rewarded(_placement: String) -> bool:
	# F10：广告脚本与埋点同一期同意门控——未同意不拉起广告。
	if not (SaveData != null and SaveData.consent_granted()):
		_last_outcome = "consent"
		return false
	if not WEB_REWARDED_ENABLED:
		_last_outcome = "no_verify"
		return false
	# 广告拦截 / 匿名代理（VPN）时智能链接只会打开拦截页，提前判定，不给假奖励
	var blocked: Variant = JavaScriptBridge.eval(
		"!!(window.__zgAdUnavailable && window.__zgAdUnavailable())", true)
	if blocked != null and bool(blocked):
		_last_outcome = "adblocked"
		return false
	if not _web_has("__adOpenSmartLink"):
		_last_outcome = "no_hook"
		return false
	if not _web_call("__adOpenSmartLink"):
		_last_outcome = "blocked"
		return false
	# 智能链接无完播回调：成功打开 + 最短展示时长保护，与源端一致
	await Engine.get_main_loop().create_timer(WEB_MIN_SECONDS).timeout
	return true


# ────────────────────────────── Android：AdMob 插件 ──────────────────────────────

## Android 侧走 JavaClassWrapper 直调 Java 静态类（android_plugins/AdMobBridge/
## src/.../AdRunner.java，jar 由 android/build/build.gradle 编进包）。
## 不走 GodotPlugin 注册链路：插件在 headless 导出时容易静默不生效，而
## JavaClassWrapper 只要类在 dex 里就能调，链路短、可验证。
const ANDROID_CLASS := "games.yidian.wscard.admob.AdRunner"

static func _android_class() -> Object:
	if not OS.has_feature("android"):
		return null
	# JavaClassWrapper 是引擎单例（不在 ClassDB 里），只能用 has_singleton 判
	if not Engine.has_singleton("JavaClassWrapper"):
		return null
	var wrapper := Engine.get_singleton("JavaClassWrapper")
	if wrapper == null:
		return null
	var cls: Variant = wrapper.call("wrap", ANDROID_CLASS)
	return cls if cls is Object else null


static func _android_show(op: String) -> bool:
	var cls := _android_class()
	if cls == null:
		return false
	cls.call("init")
	var seq := _next_seq()
	cls.call("requestAd", op, seq)
	var waited := 0.0
	while waited < AD_TIMEOUT_SEC:
		await Engine.get_main_loop().create_timer(POLL_STEP).timeout
		waited += POLL_STEP
		var raw: Variant = cls.call("pollResult", seq)
		var text := "" if raw == null else str(raw)
		if text == "":
			continue
		if op == "interstitial":
			return text == "closed"
		return text == "rewarded"
	return false


# ────────────────────────────── 工具 ──────────────────────────────

static func _next_seq() -> int:
	_seq += 1
	return int(Time.get_unix_time_from_system()) % 100000 * 1000 + _seq


static func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	return parsed if parsed is Dictionary else {}


static func _write_json(path: String, data: Dictionary) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data))
	f.close()
	return true


# ────────────────────────────── 桌面调试：测试广告预览浮层 ──────────────────────────────
# 仅 DSH_AD_TEST=1 的 DEBUG 桌面构建可用；深色全屏遮罩 + 明确「测试广告」标识 +
# 倒计时。激励：看完倒计时后按钮变「领取奖励并关闭」才返回 true，中途跳过返回 false；
# 插屏：关闭即返回。用它来验收结算页「看广告双倍」与「离场插屏」的完整交互。
static func _preview_show(op: String) -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return false
	var rewarded := op == "rewarded"
	var need := 5.0 if rewarded else 3.0
	var layer := CanvasLayer.new()
	layer.layer = 200
	tree.root.add_child(layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(root)
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.024, 0.035, 0.985)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	col.custom_minimum_size = Vector2(600, 0)
	center.add_child(col)
	var tag := Label.new()
	tag.text = "测试广告 · TEST AD · 仅本地调试"
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.add_theme_font_size_override("font_size", UI.FS_SMALL)
	tag.add_theme_color_override("font_color", UI.GOLD)
	col.add_child(tag)
	var title := Label.new()
	title.text = "激励视频广告位" if rewarded else "插屏广告位"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", UI.title_font())
	title.add_theme_font_size_override("font_size", UI.FS_H1)
	title.add_theme_color_override("font_color", UI.TEXT)
	col.add_child(title)
	var unit := Label.new()
	unit.text = ("Android and_wscard_reward / iOS ios_wscard_reward" if rewarded
			else "Android and_wscard_high / iOS ios_wscard_high")
	unit.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	unit.add_theme_font_size_override("font_size", UI.FS_TINY)
	unit.add_theme_color_override("font_color", UI.TEXT_DIM)
	col.add_child(unit)
	var note := Label.new()
	note.text = "AdMob 仅支持 Android / iOS 真机；macOS 等桌面系统没有 AdMob SDK。\n这里用明确标注的测试广告走完整交互：真实广告请安装 Android / iOS 原生包。"
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", UI.FS_SMALL)
	note.add_theme_color_override("font_color", UI.TEXT_DIM)
	col.add_child(note)
	var count := Label.new()
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	count.add_theme_font_override("font", UI.title_font())
	count.add_theme_font_size_override("font_size", UI.FS_H2)
	count.add_theme_color_override("font_color", UI.GOLD)
	col.add_child(count)
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 8)
	col.add_child(bar)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	col.add_child(row)
	var skip_btn := UI.button("跳过（不发放奖励）" if rewarded else "关闭", UI.FS_BODY)
	skip_btn.name = "AdPreviewSkip"
	skip_btn.custom_minimum_size = Vector2(200, 44)
	row.add_child(skip_btn)
	var claim_btn := UI.button("领取奖励并关闭", UI.FS_BODY)
	claim_btn.name = "AdPreviewClaim"
	claim_btn.custom_minimum_size = Vector2(200, 44)
	claim_btn.disabled = true
	claim_btn.visible = rewarded
	row.add_child(claim_btn)
	var result := {"done": false, "ok": false, "finished": false}
	skip_btn.pressed.connect(func() -> void:
		result["done"] = true
		result["ok"] = not rewarded)   # 激励未看完点跳过 → 不发奖
	claim_btn.pressed.connect(func() -> void:
		if bool(result["finished"]):
			result["done"] = true
			result["ok"] = true)
	var t0 := Time.get_ticks_msec()
	while not bool(result["done"]):
		await tree.create_timer(0.05).timeout
		if not is_instance_valid(layer) or not is_instance_valid(root):
			return false
		var el := float(Time.get_ticks_msec() - t0) / 1000.0
		var left := maxf(need - el, 0.0)
		bar.value = clampf(el / need, 0.0, 1.0)
		if left > 0.0:
			count.text = "广告倒计时 %d 秒" % int(ceil(left))
			count.add_theme_color_override("font_color", UI.GOLD)
		elif not bool(result["finished"]):
			result["finished"] = true
			claim_btn.disabled = false
			if rewarded:
				count.text = "已完整观看 · 可领取奖励"
				count.add_theme_color_override("font_color", UI.OK_GREEN)
				skip_btn.text = "放弃奖励"
			else:
				count.text = "可关闭"
				count.add_theme_color_override("font_color", UI.OK_GREEN)
	layer.queue_free()
	return bool(result["ok"])


# ────────────────────────────── Android DEBUG 真机/模拟器广告自检 ──────────────────────────────
# 只在 DEBUG 构建生效：若应用 user:// 目录下存在 ad_selftest.flag（验收时用 adb run-as 放入），
# 启动后依次走一遍真实原生 AdMob 插屏与激励（真实广告位 ID），把每一步结果写进
# user://ad_selftest_result.txt，供自动化抓取。正式构建 / 无 flag 时完全不执行。
static func debug_selftest_if_requested() -> void:
	if not OS.is_debug_build() or not OS.has_feature("android"):
		return
	if not FileAccess.file_exists("user://ad_selftest.flag"):
		return
	_debug_selftest_run()


static func _debug_selftest_write(text: String) -> void:
	var f := FileAccess.open("user://ad_selftest_result.txt", FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.close()


static func _debug_selftest_run() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	_debug_selftest_write("stage=boot available=%s\n" % str(available()))
	await tree.create_timer(4.0).timeout
	warmup()
	_debug_selftest_write("stage=warmup_done available=%s\n" % str(available()))
	await tree.create_timer(6.0).timeout   # 等 AdMob SDK 初始化 & 插屏预载
	# 调试：探测三个广告位 ID 的真实格式（日志 tag AdRunner PROBE ...）
	var _cls := _android_class()
	if _cls != null:
		_cls.call("logAdvertisingId")
		_cls.call("probeInsert")
	await tree.create_timer(4.0).timeout
	# 先验激励（AdMob 后台真实在跑的主变现位），再验插屏
	_debug_selftest_write("stage=requesting_rewarded available=%s\n" % str(available()))
	var rew: bool = await _android_show("rewarded")
	_debug_selftest_write("stage=rewarded_done ok=%s\n" % str(rew))
	await tree.create_timer(2.0).timeout
	_debug_selftest_write("stage=requesting_interstitial available=%s\n" % str(available()))
	var inter: bool = await _android_show("interstitial")
	_debug_selftest_write("stage=done rewarded=%s interstitial=%s available=%s\n" % [str(rew), str(inter), str(available())])
