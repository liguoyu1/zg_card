## 本地存档（Autoload: SaveData）。
##
## user:// 在桌面是文件、Web 是 IndexedDB、移动端是应用私有目录，
## 三端一套代码。只存设置与统计，牌局数据不进存档（牌局状态由 BattleEngine 持有）。
extends Node

signal changed
signal settings_changed

const PATH := "user://save.json"
const SAVE_VERSION := 1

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
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		_merge(data, parsed)


func save_game() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f == null:
		push_warning("存档写入失败: %s" % PATH)
		return
	f.store_string(JSON.stringify(data, "  "))
	f.close()
	changed.emit()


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
func set_pending_payment(at_msec: int, sku: String, order_id: String = "") -> void:
	data["pending_payment"] = {
		"at": at_msec, "sku": sku, "gems": int(Meta.gems), "order": order_id}
	save_game()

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
	if data.has("pending_payment"):
		data.erase("pending_payment")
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
