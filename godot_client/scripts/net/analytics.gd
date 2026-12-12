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

var _queue: Array = []
var _flushing := false
var _boot_msec := 0
var _miss_keys: Array[String] = []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_boot_msec = Time.get_ticks_msec()
	track("app_boot", {})

## 上报一个事件。params 只放 String / int / float / bool。
func track(event: String, params: Dictionary = {}) -> void:
	if not enabled:
		return
	_queue.append({
		"name": event,
		"params": _sanitize(params),
		"ts": int(Time.get_unix_time_from_system() * 1000.0),
	})
	if _queue.size() > MAX_QUEUE:
		_queue.pop_front()
	if CRITICAL.has(event):
		_flush()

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
	if _queue.is_empty() or _flushing or not enabled:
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
