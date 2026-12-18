## 本地存档（Autoload: SaveData）。
##
## user:// 在桌面是文件、Web 是 IndexedDB、移动端是应用私有目录，
## 三端一套代码。只存设置与统计，牌局数据不进存档（牌局状态由 BattleEngine 持有）。
extends Node

signal changed
signal settings_changed

const PATH := "user://save.json"
const SAVE_VERSION := 1
## 订单状态机（最终优化报告 F3）：
##   created → paid_unsettled → settled → (close)
##   created → failed_terminal → (close 或 7 天过期回收)
## 规则：唯一 clear 入口是 close_pending_payment()，且只在 SETTLED /
## FAILED_TERMINAL / 7 天过期时放行。「取消通知」只记 cancel_noticed，
## 不迁移状态、不清盘 —— Web 上伪造 status=cancel 的消息不再能抹掉待结算单。
const PAY_CREATED := "created"
const PAY_PAID_UNSETTLED := "paid_unsettled"
const PAY_SETTLED := "settled"
const PAY_FAILED_TERMINAL := "failed_terminal"
## 待结算单最长保留期：超过即视为 failed_terminal，允许 close 回收。
const PAY_EXPIRE_MS := 7 * 24 * 3600 * 1000

var data: Dictionary = {}


func _ready() -> void:
	load_game()
	_apply_settings()


func _default() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"settings": {
			"locale": "",
			"sfx": 0.8,
			"music": 0.35,
			"animations": true,
			"difficulty": 1,
		},
		"progress": {
			"matches": 0,
			"wins": 0,
			"losses": 0,
			"draws": 0,
			"streak": 0,
			"best_streak": 0,
		},
		"last_hero": "",
		"owned_heroes": [],
	}


func load_game() -> void:
	data = _default()
	if not FileAccess.file_exists(PATH):
		return
	var text := FileAccess.get_file_as_string(PATH)
	if text.length() > 4_000_000:
		# 异常巨大的存档多半是写坏了：备份后按新档处理，不崩、不合并
		_backup_corrupt(text)
		return
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		# 逐字段类型校验（RK-12/ST-07）：settings 类型污染曾把启动整条打断。
		# 类型不对的字段直接丢弃，保持默认值；pending_payment 永远保留
		# （那是资金凭据，宁可留着也不静默丢）。
		_merge(data, _sanitize_loaded(parsed))
		_normalize_pending()


func save_game() -> void:
	# 原子写（RK-12）：先写临时文件再 rename，进程被杀/断电不会留下半个 JSON。
	var tmp := PATH + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_warning("存档写入失败: %s" % tmp)
		return
	f.store_string(JSON.stringify(data, "  "))
	f.close()
	var err := DirAccess.rename_absolute(tmp, PATH)
	if err != OK:
		# rename 失败（个别平台不支持覆盖）退回整写：至少数据是完整的
		var f2 := FileAccess.open(PATH, FileAccess.WRITE)
		if f2 != null:
			f2.store_string(JSON.stringify(data, "  "))
			f2.close()
		DirAccess.remove_absolute(tmp)
	changed.emit()


## 加载期逐字段类型校验：只认我们写过的形状，其它一律丢默认。
func _sanitize_loaded(parsed: Dictionary) -> Dictionary:
	var out := _default()
	var raw_version: Variant = parsed.get("version", SAVE_VERSION)
	if raw_version is int or raw_version is float:
		out["version"] = int(raw_version)
	var settings: Variant = parsed.get("settings", null)
	if settings is Dictionary:
		for k in out["settings"].keys():
			var v: Variant = (settings as Dictionary).get(k, null)
			if v != null and typeof(v) == typeof(out["settings"][k]):
				out["settings"][k] = v
		# consent 三态（null=未询问 / true / false），不在类型化默认里，单独搬运
		if (settings as Dictionary).has("consent"):
			var cv: Variant = (settings as Dictionary)["consent"]
			if cv == null or cv is bool:
				out["settings"]["consent"] = cv
	var progress: Variant = parsed.get("progress", null)
	if progress is Dictionary:
		for k in out["progress"].keys():
			var v: Variant = (progress as Dictionary).get(k, null)
			if v != null and typeof(v) == typeof(out["progress"][k]):
				out["progress"][k] = v
	if parsed.get("last_hero", null) is String:
		out["last_hero"] = parsed["last_hero"]
	if parsed.get("owned_heroes", null) is Array:
		var heroes: Array = []
		for h in parsed["owned_heroes"]:
			if h is String:
				heroes.append(h)
		out["owned_heroes"] = heroes
	# pending_payment 单独校验：损坏时也要保住里面能读出的资金凭据
	var pend: Variant = parsed.get("pending_payment", null)
	if pend is Dictionary:
		out["pending_payment"] = pend
	return out


## 坏档备份：.corrupt.<时间戳>，供事后取证；不覆盖旧备份。
func _backup_corrupt(raw_text: String) -> void:
	var ts := Time.get_datetime_string_from_system().replace(":", "").replace(" ", "_")
	var bak := PATH + ".corrupt." + ts
	var f := FileAccess.open(bak, FileAccess.WRITE)
	if f != null:
		f.store_string(raw_text)
		f.close()
	push_warning("存档损坏，已备份到 %s" % bak)


## 补齐旧存档缺失的状态机字段；未知状态一律按 created 重新起跑。
func _normalize_pending() -> void:
	if not data.has("pending_payment"):
		return
	var p: Dictionary = data["pending_payment"]
	var st := str(p.get("state", ""))
	if st != PAY_CREATED and st != PAY_PAID_UNSETTLED and st != PAY_SETTLED and st != PAY_FAILED_TERMINAL:
		p["state"] = PAY_CREATED
	data["pending_payment"] = p


func _merge(base: Dictionary, incoming: Dictionary) -> void:
	for k in incoming:
		var v: Variant = incoming[k]
		if v is Dictionary and base.get(k) is Dictionary:
			_merge(base[k], v)
		else:
			base[k] = v


func _apply_settings() -> void:
	var saved_locale := str(data["settings"].get("locale", ""))
	if saved_locale != "" and Locale.SUPPORTED.has(saved_locale):
		Locale.set_locale(saved_locale)
	Locale.locale_changed.connect(_on_locale_changed)


func _on_locale_changed(new_code: String) -> void:
	data["settings"]["locale"] = new_code
	save_game()
	settings_changed.emit()


func get_setting(key: String, fallback: Variant = null) -> Variant:
	return data.get("settings", {}).get(key, fallback)


func set_setting(key: String, value: Variant) -> void:
	data["settings"][key] = value
	save_game()
	settings_changed.emit()


## ── 数据上报同意（RK-10 / F10 / SEC-12）────────────────────
## 三态：键不存在 = 未询问；true = 允许；false = 拒绝。
## 未同意/拒绝时：埋点零上报，广告不给奖励（合规门控）。

func consent_asked() -> bool:
	return data["settings"].has("consent")


func consent_granted() -> bool:
	return data["settings"].get("consent", false) == true


func set_consent(v: bool) -> void:
	data["settings"]["consent"] = v
	save_game()
	settings_changed.emit()

## ── 支付途中状态 ────────────────────────────────────────────
## Web/Android 点「购买」是同页跳去 Xsolla，付完跳回来整页重载，
## 内存里记什么都不剩。所以发起支付前把时间戳落到存档，回来再问服务端
## 「这个时刻之后有没有 Xsolla 入账」，有就补发并回到商店页。
## 单独占一个键而不是塞进 settings：它不是一个设置项，
## 也不该触发 settings_changed 让无关的界面跟着刷新。

## 记下「有一笔支付在等结果」。
##
## order_id 必须一起存：付款回来时要靠它/它的 invoice 去问服务端这笔单子成没成。
## 早先只存了时间和 sku，回来时根本没法定位是哪一单，只能干等——这就是
## 「数据库已经加钻、前端还是旧数字」的根因之一。
func set_pending_payment(at_msec: int, sku: String, order_id: String = "",
		nonce: String = "") -> void:
	data["pending_payment"] = {
		"at": at_msec, "sku": sku, "gems": int(Meta.gems), "order": order_id,
		"state": PAY_CREATED,
		"nonce": nonce if nonce != "" else _new_nonce()}
	save_game()


func _new_nonce() -> String:
	# 一次性随机串：回跳/postMessage 通知必须带同一个值才算数，
	# 伪造通知拿不到它（它只存在本地存档里，没发给任何人）。
	var bytes := PackedByteArray()
	bytes.resize(12)
	for i in bytes.size():
		bytes[i] = randi() % 256
	return bytes.hex_encode()

## 支付窗口/浏览器带回来的单号写进待结算记录，供 _settle 直接定位订单。
func set_pending_invoice(invoice: String) -> void:
	var p := pending_payment()
	if p.is_empty():
		return
	p["invoice"] = invoice
	data["pending_payment"] = p
	save_game()

func pending_payment() -> Dictionary:
	var p: Variant = data.get("pending_payment", null)
	return p if p is Dictionary else {}

## Xsolla 跳回来时 URL 上的支付结果（status / invoice_id / user_id）。
##
## 只存在内存里不落盘：这是「这一次重载带回来的事实」，重启游戏再弹一遍
## 「支付成功」纯属骚扰。启动后商店页取一次就没了。
var _payment_return: Dictionary = {}

func set_payment_return(ret: Dictionary) -> void:
	_payment_return = ret.duplicate()

func take_payment_return() -> Dictionary:
	var r := _payment_return
	_payment_return = {}
	return r

func clear_pending_payment() -> void:
	close_pending_payment()

## ── 订单状态机迁移（唯一合法入口）──────────────────────────

func mark_payment_paid_unsettled() -> void:
	_set_pay_state(PAY_PAID_UNSETTLED)


func mark_payment_settled() -> void:
	_set_pay_state(PAY_SETTLED)


## 「取消/失败」通知：只记录，不清盘、不迁移状态（F3：伪造 cancel 不清单）。
func notice_payment_cancel() -> void:
	if data.has("pending_payment"):
		var p: Dictionary = data["pending_payment"]
		p["cancel_noticed"] = true
		data["pending_payment"] = p
		save_game()


## 唯一的清盘入口。放行条件：SETTLED / FAILED_TERMINAL / 超 7 天。
## 返回是否真的清掉了（调用方据此决定要不要给「仍处理中」的交代）。
func close_pending_payment() -> bool:
	var p := pending_payment()
	if p.is_empty():
		return false
	var st := str(p.get("state", PAY_CREATED))
	var age := int(Time.get_unix_time_from_system() * 1000.0) - int(p.get("at", 0))
	if st != PAY_SETTLED and st != PAY_FAILED_TERMINAL and age < PAY_EXPIRE_MS:
		# 还在途（created / paid_unsettled）且没过期：保单，不清。
		return false
	data.erase("pending_payment")
	save_game()
	return true


func _set_pay_state(st: String) -> void:
	if not data.has("pending_payment"):
		return
	var p: Dictionary = data["pending_payment"]
	p["state"] = st
	data["pending_payment"] = p
	save_game()


func progress() -> Dictionary:
	return data.get("progress", {})


func record_result(won: bool, draw: bool = false) -> void:
	var p: Dictionary = data["progress"]
	p["matches"] = int(p.get("matches", 0)) + 1
	if draw:
		p["draws"] = int(p.get("draws", 0)) + 1
	elif won:
		p["wins"] = int(p.get("wins", 0)) + 1
		p["streak"] = int(p.get("streak", 0)) + 1
		p["best_streak"] = maxi(int(p.get("best_streak", 0)), int(p["streak"]))
	else:
		p["losses"] = int(p.get("losses", 0)) + 1
		p["streak"] = 0
	save_game()


func remember_hero(hero_id: String) -> void:
	data["last_hero"] = hero_id
	save_game()


func last_hero() -> String:
	return str(data.get("last_hero", ""))
