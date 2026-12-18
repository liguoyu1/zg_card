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
##   插屏（对局开始前）  iOS 7520324291   Android 9905321196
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
