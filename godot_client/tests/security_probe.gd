## 安全回归探针（最终优化报告 §5 / multi_B1 §4.1 的 SEC 用例，本地可验证子集）。
##
##   godot --headless --path . tests/security_probe.tscn
##
## 全部无网、无 UI：只验客户端侧的资金/订单/隐私防线本身。
## 通过时打印 SEC OK (n checks) 并以退出码 0 结束；任何一条失败退出码 1。
## run_all.sh 对它做退出码 + 断言计数双校验（F16）。
extends Node

var _failures: Array[String] = []
var _checks := 0
## user:// 文件备份（跑完还原，不污染开发者本机存档）
var _bak: Dictionary = {}


func _ready() -> void:
	print("=== security probe ===")
	_isolate()
	_test_pay_state_machine()
	_test_forged_cancel()
	_test_settle_only_clears()
	_test_save_pollution()
	_test_atomic_write()
	_test_no_local_mint()
	_test_reward_id_idempotent()
	_test_cloud_no_money_fields()
	_test_sync_refused()
	_test_consent_gate()
	_test_debug_grant_gate()
	_test_source_guards()
	_restore()
	print("---")
	if _failures.is_empty():
		print("SEC OK (%d checks)" % _checks)
		get_tree().quit(0)
	else:
		print("SEC FAILED %d / %d" % [_failures.size(), _checks])
		for f in _failures:
			print("  ✗ " + f)
		get_tree().quit(1)


func check(cond: bool, what: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(what)
		print("  ✗ " + what)


func _isolate() -> void:
	for p in [SaveData.PATH, "user://meta.json", "user://analytics.json"]:
		if FileAccess.file_exists(p):
			_bak[p] = true
			DirAccess.rename_absolute(p, p + ".secbak")
	# 干净存档起点
	SaveData.data = SaveData._default()
	SaveData.save_game()
	Meta.pending_rewards = []
	Meta.spend_sync_enabled = true


func _restore() -> void:
	for p in _bak.keys():
		var full := str(p)
		if FileAccess.file_exists(full):
			DirAccess.remove_absolute(full)
		if FileAccess.file_exists(full + ".secbak"):
			DirAccess.rename_absolute(full + ".secbak", full)
	# 还原内存态，避免影响同进程后续（无）与本机下次启动
	SaveData.load_game()


# ── SEC-01 / SEC-02 / SEC-03 / SEC-14：订单状态机 ──────────

func _test_pay_state_machine() -> void:
	print("[pay state machine]")
	SaveData.set_pending_payment(int(Time.get_unix_time_from_system() * 1000), "gems_60", "ord_1")
	check(str(SaveData.pending_payment().get("state")) == SaveData.PAY_CREATED,
			"新订单初始应为 created")
	check(str(SaveData.pending_payment().get("nonce", "")) != "",
			"新订单应带一次性 nonce（F3）")
	# SEC-14：paid_unsettled（未知）不得清盘
	SaveData.mark_payment_paid_unsettled()
	check(not SaveData.close_pending_payment(), "paid_unsettled 不得清盘（SEC-14）")
	check(not SaveData.pending_payment().is_empty(), "paid_unsettled 清盘被拒后订单仍在")
	# SEC-03：SETTLED 是唯一可清的终态
	SaveData.mark_payment_settled()
	check(SaveData.close_pending_payment(), "SETTLED 应允许清盘")
	check(SaveData.pending_payment().is_empty(), "SETTLED 清盘后订单应移除")


func _test_forged_cancel() -> void:
	print("[forged cancel]")
	SaveData.set_pending_payment(int(Time.get_unix_time_from_system() * 1000), "gems_60", "ord_2")
	# 伪造 cancel 通知：只记 cancel_noticed，不迁移状态、不清盘
	SaveData.notice_payment_cancel()
	check(not SaveData.pending_payment().is_empty(), "伪造 cancel 不得清掉订单（SEC-02）")
	check(bool(SaveData.pending_payment().get("cancel_noticed", false)),
			"取消通知应记录 cancel_noticed")
	check(str(SaveData.pending_payment().get("state")) == SaveData.PAY_CREATED,
			"取消通知不得迁移状态（URL status 不迁移）")
	SaveData.mark_payment_settled()
	check(SaveData.close_pending_payment(), "取消后若服务端确认 SETTLED 仍可正常清盘")


# ── SEC-01 掉单保活：查询失败=未知，不清 ───────────────────

func _test_settle_only_clears() -> void:
	print("[settle discipline]")
	SaveData.set_pending_payment(int(Time.get_unix_time_from_system() * 1000), "gems_60", "ord_3")
	# iap.settle_pending_payment 在未到账时必须保单——这里直接验证其落点状态
	SaveData.mark_payment_paid_unsettled()
	var p := SaveData.pending_payment()
	check(not p.is_empty() and str(p.get("state")) == SaveData.PAY_PAID_UNSETTLED,
			"未到账订单必须保留且标记 paid_unsettled（SEC-01）")
	# 7 天过期回收：把 at 拨回 8 天前 → close 放行
	SaveData.data["pending_payment"]["at"] = \
			int(Time.get_unix_time_from_system() * 1000.0) - 8 * 24 * 3600 * 1000
	check(SaveData.close_pending_payment(), "超 7 天的在途订单应被回收（F3）")


# ── SEC-11：存档污染不崩 + pending 保留；原子写 ─────────────

func _test_save_pollution() -> void:
	print("[save pollution]")
	# 写一份类型污染的存档：settings 变字符串、progress 变数组，
	# 但 pending_payment 是合法字典（资金凭据必须保住）
	var evil := "{\"settings\": \"polluted\", \"progress\": [1,2,3], " + \
			"\"pending_payment\": {\"at\": 1700000000000, \"sku\": \"x\", \"state\": \"created\", \"nonce\": \"ab\"}}"
	var f := FileAccess.open(SaveData.PATH, FileAccess.WRITE)
	f.store_string(evil)
	f.close()
	SaveData.load_game()  # 不得崩（崩了进程直接死，跑不到这里）
	check(SaveData.data["settings"] is Dictionary, "settings 污染应回落默认字典（SEC-11）")
	check(int(SaveData.data["settings"].get("sfx", -1)) == 0 or
			typeof(SaveData.data["settings"].get("sfx")) == TYPE_FLOAT,
			"settings 字段应保持默认类型")
	check(not SaveData.pending_payment().is_empty(),
			"污染存档中的 pending_payment 必须保留（资金凭据）")
	check(str(SaveData.pending_payment().get("nonce", "")) == "ab",
			"pending_payment 内容应原样保留")


func _test_atomic_write() -> void:
	print("[atomic write]")
	SaveData.set_setting("animations", true)
	check(FileAccess.file_exists(SaveData.PATH), "save_game 应产出存档文件")
	check(not FileAccess.file_exists(SaveData.PATH + ".tmp"),
			"原子写完成后不应残留 .tmp（RK-12）")


# ── SEC-04/05/07/15：本地不造值 ────────────────────────────

func _test_no_local_mint() -> void:
	print("[no local mint]")
	Meta.gold = 1000
	Meta.gems = 600
	Meta.collection = {"B001": 2}
	var gold0 := Meta.gold
	var gems0 := Meta.gems
	# SEC-04/05：对局奖励不落本地（卡与金都进待入账）
	var cards0 := int(Meta.card_count("B001"))
	Meta.record_match({"won": true, "hero_id": "H_X", "damage": 5})
	check(Meta.gold == gold0, "对局奖励不得直接进本地金币（RK-19/F1）")
	check(int(Meta.card_count("B001")) == cards0, "对局奖励卡不得直接进本地收藏")
	check(Meta.pending_count() >= 2, "对局奖励应产生待入账（gold+card）")
	# SEC-15：离线分解不造钻、不扣卡
	Meta.disenchant_transport = func(_id: String, _g: int, _go: int) -> Dictionary:
		return {}
	var r: Dictionary = await Meta.disenchant_card("B001")
	check(bool(r.get("pending", false)), "离线分解应返回 pending")
	check(Meta.gems == gems0, "离线分解不得本地加钻（SEC-15）")
	check(int(Meta.card_count("B001")) == cards0, "离线分解不得本地扣卡（云档 PUT 闭环）")
	Meta.disenchant_transport = Callable()
	# SEC-07：离线兑换不造金
	var gold1 := Meta.gold
	check(await Meta.exchange_gold(20, 1000), "离线兑换应成功受理（排队）")
	check(Meta.gold == gold1, "离线兑换不得本地加金币（SEC-07）")
	check(Meta.pending_count() > 0, "离线兑换应产生 exchange 待入账")
	# 签到缺字段不加钱（SEC-08）：修复后 UI 不再走本地 add_gold 兜底，
	# 这里验源码层面兜底已移除
	var shop_src := FileAccess.get_file_as_string("res://scripts/ui/shop_screen.gd")
	var menu_src := FileAccess.get_file_as_string("res://scripts/ui/main_menu.gd")
	check(not shop_src.contains("Meta.add_gold(gained)"),
			"商店签到不得保留本地 add_gold 兜底（SEC-08）")
	check(not menu_src.contains("Meta.add_gold(gold)"),
			"首页签到不得保留本地 add_gold 兜底（SEC-08）")


func _test_reward_id_idempotent() -> void:
	print("[reward id]")
	Meta.pending_rewards = []
	var id1 := Meta.queue_pending("gold", {"amount": 50, "id": "fixed_reward_id"})
	var id2 := Meta.queue_pending("gold", {"amount": 50, "id": "fixed_reward_id"})
	check(id1 == id2, "同 reward_id 应返回同一 id")
	check(Meta.pending_count() == 1, "同 reward_id 不得重复入队（SEC-16）")
	Meta.pending_rewards = []


# ── SEC-09：云档不携带资金字段 + baseVersion ────────────────

func _test_cloud_no_money_fields() -> void:
	print("[cloud fields]")
	var pd := Cloud.to_player_data()
	check(not pd.has("gold") and not pd.has("gems"), "云档不得携带 gold/gems（SEC-09）")
	check(not pd.has("rankScore") and not pd.has("stats"), "云档不得携带 rankScore/stats（SEC-09）")
	check(pd.has("unlockedCards") and pd.has("unlockedHeroes"), "云档必须保留资产（收藏/英雄）")
	var api_src := FileAccess.get_file_as_string("res://scripts/net/api_client.gd")
	check(api_src.contains("baseVersion"), "save_upload 必须带 baseVersion（SEC-09）")


# ── RK-01：客户端禁止上报余额 ──────────────────────────────

func _test_sync_refused() -> void:
	print("[sync refused]")
	var r: Dictionary = await Api.sync_balance(99999, 99999)
	check(not bool(r.get("ok", true)) and bool(r.get("refused", false)),
			"sync_balance 必须拒绝（RK-01）")


# ── SEC-12：未同意零上报 ───────────────────────────────────

func _test_consent_gate() -> void:
	print("[consent]")
	var was := Analytics.consented
	Analytics.consented = false
	Analytics._queue = []
	Analytics.track("app_boot", {})
	Analytics.track("home_ready", {})
	check(Analytics._queue.size() == 2, "未同意时事件只进本地队列")
	await Analytics._flush()
	check(Analytics._queue.size() == 2, "未同意时 flush 不得出网清队（SEC-12）")
	check(not Analytics.consented, "未同意状态不得自动翻转")
	# 拒绝落盘 + 内存态
	Analytics.set_consent(false)
	check(not Analytics.consented and not SaveData.consent_granted(),
			"拒绝应同时更新内存与存档")
	check(SaveData.consent_asked(), "拒绝后应标记为已询问（不再重复弹窗）")
	Analytics.consented = was
	Analytics._queue = []


# ── SEC-13：非 debug 不发钻 + RK-16/RK-08 源码门禁 ──────────

func _test_debug_grant_gate() -> void:
	print("[debug gates]")
	var iap_src := FileAccess.get_file_as_string("res://scripts/net/iap.gd")
	check(iap_src.contains("OS.is_debug_build()"),
			"本地 StoreKit 发钻必须有 is_debug_build 门禁（SEC-13）")
	if OS.is_debug_build():
		check(Iap._is_local_store_test({"transactionId": ""}),
				"debug 构建下本地 StoreKit 交易应被识别（真机联调用）")
	else:
		check(not Iap._is_local_store_test({"transactionId": ""}),
				"非 debug 构建绝不识别本地交易（SEC-13）")
	var api_src := FileAccess.get_file_as_string("res://scripts/net/api_client.gd")
	check(api_src.contains("OS.is_debug_build()"),
			"ZG_API_BASE 覆盖必须有 debug 门禁（RK-16）")
	var ad_src := FileAccess.get_file_as_string("res://scripts/net/ad_service.gd")
	check(ad_src.contains("WEB_REWARDED_ENABLED := false"),
			"Web 激励发奖必须默认关闭直至 S2S 凭证落地（RK-08）")
	var battle_src := FileAccess.get_file_as_string("res://scripts/ui/battle_screen.gd")
	check(battle_src.contains("\"matchId\": _match_id"),
			"对局上报必须携带 matchId（SEC-10）")
	check(not battle_src.contains("Api.sync_balance("),
			"对局结算不得再调 sync_balance（RK-01）")


func _test_source_guards() -> void:
	print("[source guards]")
	var shop_src := FileAccess.get_file_as_string("res://scripts/ui/shop_screen.gd")
	check(shop_src.contains("notice_payment_cancel()"), "商店取消通知不得直接清盘（F3）")
	check(shop_src.contains("mark_payment_paid_unsettled()"), "商店未到账必须保单（SEC-01）")
	var iap_src := FileAccess.get_file_as_string("res://scripts/net/iap.gd")
	check(iap_src.contains("__zgAllowedOrigins"), "postMessage 必须校验 origin 白名单（F3）")
	check(iap_src.contains("mark_payment_settled()"), "settle 必须走状态机（F3）")
	var save_src := FileAccess.get_file_as_string("res://scripts/app/save_data.gd")
	check(save_src.contains("close_pending_payment"), "清盘必须收敛到唯一 close（F3）")
	check(save_src.contains(".tmp"), "存档必须原子写（RK-12）")
