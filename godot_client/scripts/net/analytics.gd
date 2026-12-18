## 埋点（Autoload: Analytics）——对齐 Flutter `lib/data/analytics/`。
##
## 口径与源端一致，只搬四件事：
##   · 事件名走服务端白名单（server/routes/api/[...].ts 的 ANALYTICS_EVENTS）；
##   · 批量上报，请求体外层带一次 clientId / accountId / platform / locale；
##   · 关键事件（app_boot / home_ready / battle_begin）立即发，其余先入队；
##   · 队列上限 120，满了丢最旧的；任何失败都静默丢弃，绝不挡游戏。
##
## 客户端标识用 `Api.device_id`（安装即稳定的随机串），账号标识用 `Api.player_id`，
## 两者分开上报，后台据此把「设备 → 账号」串起来，登录前的游客阶段也能归到同一人。
extends Node

const ENDPOINT := "/api/analytics/event"
const MAX_QUEUE := 120
const MAX_MISS_KEYS := 10
## 首屏/开打这类事件立刻发，不等批次：它们决定了漏斗能不能算
const CRITICAL := ["app_boot", "home_ready", "battle_begin"]

var enabled := true

## 同意门控（RK-10 / F10 / SEC-12）：未同意/拒绝时——
##   · track() 只进本地最小队列（无身份字段，队列上限 30）；
##   · _flush / sendBeacon 镜像 / day_return 全部不发；
##   · 同意后立即补发积压队列。
## 身份字段（clientId/accountId）只在 flush 时拼接，未同意时永远不会出网。
var consented := false

## 未同意时的本地最小队列上限（同意后统一补发）
const PRE_CONSENT_MAX := 30

var _queue: Array = []
var _flushing := false
var _boot_msec := 0
var _miss_keys: Array[String] = []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_boot_msec = Time.get_ticks_msec()
	consented = SaveData.consent_granted()
	_install_web_unload_hook()
	track("app_boot", {})
	_log_returning_visitor.call_deferred()

## 上报一个事件。params 只放 String / int / float / bool。
func track(event: String, params: Dictionary = {}) -> void:
	if not enabled:
		return
	_queue.append({
		"name": event,
		"params": _sanitize(params),
		"ts": int(Time.get_unix_time_from_system() * 1000.0),
	})
	if _queue.size() > (PRE_CONSENT_MAX if not consented else MAX_QUEUE):
		_queue.pop_front()
	if not consented:
		# 未同意：只排队，零出网（SEC-12）
		return
	if CRITICAL.has(event):
		_flush()
	else:
		_mirror_pending()

## 开屏到首屏可交互的毫秒数（home_ready 的 boot_ms 参数）
func boot_ms() -> int:
	return Time.get_ticks_msec() - _boot_msec

## 文案缺口：同一次运行里最多报 10 个键，避免刷爆日志表
func track_l10n_miss(key: String) -> void:
	if _miss_keys.size() >= MAX_MISS_KEYS or _miss_keys.has(key):
		return
	_miss_keys.append(key)
	track("l10n_miss", {
		"keys": ",".join(_miss_keys),
		"count": _miss_keys.size(),
		"locale": Locale.code if Locale != null else "",
	})

## 立即发出队列。失败静默（埋点不是关键路径）。
func flush() -> void:
	await _flush()

func _flush() -> void:
	if not consented or not enabled:
		return
	if _queue.is_empty() or _flushing:
		return
	_flushing = true
	var batch := _queue.duplicate()
	_queue.clear()
	var api := get_node_or_null("/root/Api")
	if api == null:
		_flushing = false
		return
	var body := {
		"clientId": str(api.device_id),
		"platform": _platform_name(),
		"locale": Locale.code if Locale != null else "",
		"events": batch,
	}
	var pid := str(api.player_id)
	if pid != "":
		body["accountId"] = pid
	await api.post(ENDPOINT, body)
	_flushing = false
	_mirror_pending()

func _platform_name() -> String:
	# 加 godot_ 前缀：platform 字段原本只有 web/android/ios，
	# Godot 版和 Flutter 版在 Web 上都报 "web"，后台根本分不清是哪套客户端 ——
	# 看报表会以为新版没埋点。前缀让两套客户端的数据可以分开统计，
	# 服务端字段长度 16，放得下。
	if OS.has_feature("web"):
		return "godot_web"
	if OS.has_feature("ios"):
		return "godot_ios"
	if OS.has_feature("android"):
		return "godot_android"
	return "godot_desktop"

## 服务端只收标量：把 Null 和嵌套结构压成字符串，避免整批被拒
func _sanitize(params: Dictionary) -> Dictionary:
	var out := {}
	for k in params:
		var v: Variant = params[k]
		if v == null:
			continue
		if v is String or v is int or v is float or v is bool:
			out[str(k)] = v
		else:
			out[str(k)] = str(v)
	return out


# ── 留存基线（day_return）────────────────────────────────────
## 与 Flutter analytics.dart:64-81 同口径：
##   首次访问不算回访；同日内刷新不算；隔 >=1 天才报 day_return，
##   params: day = 间隔天数，reason = first_return（第 2 次访问）/ repeat。
## Godot 之前完全没实现，重构版上线后 D1/D7 留存断档。
const _VISIT_FILE := "user://analytics.json"

func _log_returning_visitor() -> void:
	if not enabled or not consented:
		return
	var d := {}
	if FileAccess.file_exists(_VISIT_FILE):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(_VISIT_FILE))
		if parsed is Dictionary:
			d = parsed
	var last := int(d.get("last_visit_ms", 0))
	var count := int(d.get("visit_count", 0)) + 1
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	d["last_visit_ms"] = now
	d["visit_count"] = count
	var f := FileAccess.open(_VISIT_FILE, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(d))
		f.close()
	if last == 0:
		return
	var gap_days := (now - last) / 86400000
	if gap_days < 1:
		return
	track("day_return", {"day": gap_days, "reason": "first_return" if count == 2 else "repeat"})
	_mirror_pending()


# ── Web 关页兜底（sendBeacon）────────────────────────────────
## Godot 之前只用 HTTPRequest POST，关标签页/切后台时队列里最多 120 条直接丢，
## 首局漏斗后半段大量缺失。对齐 Flutter analytics_sink_web.dart 的
## pagehide + visibilitychange 处理：把待发队列镜像到 window.__gdPendingBody，
## 页面隐藏时用 navigator.sendBeacon 发出去（浏览器保证关页也会发）。
func _install_web_unload_hook() -> void:
	if not OS.has_feature("web"):
		return
	JavaScriptBridge.eval("""
if (!window.__gdAnalyticsHooked) {
  window.__gdAnalyticsHooked = true;
  var sendPending = function() {
    var b = window.__gdPendingBody;
    if (!b) return;
    try {
      var ok = navigator.sendBeacon('/api/analytics/event', new Blob([b], {type: 'application/json'}));
      if (ok) window.__gdPendingBody = null;
    } catch (e) {}
  };
  window.addEventListener('pagehide', sendPending);
  document.addEventListener('visibilitychange', function() {
    if (document.visibilityState === 'hidden') sendPending();
  });
}
""", true)


func _mirror_pending() -> void:
	# 未同意时不镜像：beacon 请求体会带 clientId/accountId（身份外泄）。
	if not OS.has_feature("web") or not consented:
		return
	if _queue.is_empty():
		JavaScriptBridge.eval("window.__gdPendingBody = null;", true)
		return
	var api := get_node_or_null("/root/Api")
	if api == null:
		return
	var body := {
		"clientId": str(api.device_id),
		"platform": _platform_name(),
		"locale": Locale.code if Locale != null else "",
		"events": _queue.duplicate(),
	}
	var pid := str(api.player_id)
	if pid != "":
		body["accountId"] = pid
	var js := "window.__gdPendingBody = " + JSON.stringify(body) + ";"
	JavaScriptBridge.eval(js, true)


## 设置页/首启弹窗调这个。同意后立即补发积压事件。
func set_consent(v: bool) -> void:
	SaveData.set_consent(v)
	consented = v
	if v:
		_log_returning_visitor()
		_flush()
