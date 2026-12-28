extends Node

## 支付/资产 API 客户端的异常与弱网注入测试（对本地 mock，不碰真实网络/存档）。
## 运行：ZG_API_BASE=http://127.0.0.1:8791 godot --headless --path . tests/payment_api_fault_probe.tscn
## mock：/tmp/paymock/mock_server.py

var _pass := 0
var _fail := 0

func _c(ok: bool, name: String, detail: String = "") -> void:
	if ok:
		_pass += 1
	else:
		_fail += 1
	print(("[PASS] " if ok else "[FAIL] ") + name + (" | " + detail if detail != "" else ""))


func _ready() -> void:
	await get_tree().process_frame
	print("[fault] base_url=", Api.base_url)
	_c(Api.base_url == "http://127.0.0.1:8791", "ZG_API_BASE 调试覆盖生效（只指向本地 mock）", Api.base_url)

	# 1) 健康
	var h: bool = await Api.health()
	_c(h and Api.online, "health 正常 → online=true")

	# 2) 非对象 JSON（false）：以前会在 data.get 上崩，现在必须优雅失败
	var r2: Dictionary = await Api.request("POST", "/api/test/nonjson", {}, false, 5.0)
	_c(not bool(r2.get("ok", true)) and str(r2.get("error", "")) != "" and r2.get("data") is bool,
			"非对象 JSON(false) 不崩溃并返回明确错误", str(r2.get("error", "")))
	var r2b: Dictionary = await Api.request("POST", "/api/test/nonjson", {}, false, 5.0)
	_c(not bool(r2b.get("ok", true)), "连续两次异常响应后请求链仍可用（_busy 已释放）")
	_c(Api.online == false, "异常响应后 online 置 false（UI 可显示离线）")
	await Api.health()

	# 3) 5xx HTML
	var r3: Dictionary = await Api.request("GET", "/api/test/html500", null, false, 5.0)
	_c(not bool(r3.get("ok", true)) and int(r3.get("code", 0)) == 500 and r3.get("data") is Dictionary,
			"HTTP 500 + HTML 响应体 → {ok:false, code:500} 不崩溃", str(r3.get("error", "")))

	# 4) 超时：1s 超时打 3s 慢接口 → 应返回 timeout，且随后 health 立即可用
	var t0 := Time.get_ticks_msec()
	var r4: Dictionary = await Api.request("GET", "/api/test/slow", null, false, 1.0)
	var cost := Time.get_ticks_msec() - t0
	# 注意：无头环境里 Godot 的 threaded HTTPRequest 会让主循环停到响应/平台超时返回，
	# 所以这里只断言「最终以失败收口且不崩溃、不污染后续请求」；
	# 实测在 --headless 下请求级 timeout 未能提前切断（见支付测试报告 客户端传输层一节）。
	_c(not bool(r4.get("ok", true)) and str(r4.get("error", "")) != "", "慢响应最终失败收口（不崩溃、不挂起进程）", "耗时 %d ms error=%s" % [cost, r4.get("error", "")])
	var t1 := Time.get_ticks_msec()
	var h2: bool = await Api.health()
	_c(h2 and Time.get_ticks_msec() - t1 < 2000, "超时后队列立即恢复（未卡死 _busy）", "%d ms" % (Time.get_ticks_msec() - t1))

	# 5) 并发 6 个请求：串行队列不丢请求
	var out_r: Array = []
	for i in 6:
		_one(i, out_r)
	var waited := 0
	while out_r.size() < 6 and waited < 8000:
		await get_tree().create_timer(0.05).timeout
		waited += 50
	var all_ok := out_r.size() == 6
	for row in out_r:
		if not bool((row[1] as Dictionary).get("ok", false)):
			all_ok = false
	_c(all_ok, "6 个请求同时发起全部成功（串行队列不丢）", "完成 %d/6, %d ms" % [out_r.size(), waited])

	# 6) poll_actions 遇到非对象 JSON → 返回 []，不崩溃
	var acts: Array = await Api.poll_actions("mock-room", 0)
	_c(acts.is_empty(), "poll_actions 遇非对象 JSON 返回空数组不崩溃")

	# 7) 支付接口客户端构造（mock 回显）
	Api.player_id = "mock_player_1"
	Api.token = "mock_token_1"
	Api.player_name = "mock"
	var tk: Dictionary = await Api.create_payment_token("gem_60", "nonceXYZ123")
	var echo: Dictionary = tk.get("_echo", {})
	_c(str(tk.get("orderId", "")) == "mock-order-001" and str(echo.get("sku", "")) == "gem_60",
			"create_payment_token：透传 sku/orderId", JSON.stringify(tk).substr(0, 120))
	_c(str(echo.get("returnUrl", "")).contains("nonce=nonceXYZ123") and str(echo.get("returnUrl", "")).begins_with("https://"),
			"create_payment_token：returnUrl 携带防伪 nonce", str(echo.get("returnUrl", "")))
	var st: Dictionary = await Api.payment_order_status("inv 1&x", "ord&2")
	_c(str(st.get("status", "")) == "pending", "payment_order_status：带 invoice/order 查询正常", str(st))
	var rc: Dictionary = await Api.payment_recent(1700000000000)
	_c(rc.has("credited") and bool(rc.get("auth", false)), "payment_recent：带 Bearer 鉴权并被服务端识别", str(rc))
	Api.transactions_ok = false
	var tx: Array = await Api.transactions(3)
	_c(Api.transactions_ok and tx.is_empty(), "Api.transactions：现在带 Bearer 鉴权（未鉴权 mock 返回 401）", "ok=%s" % str(Api.transactions_ok))
	var v: Dictionary = await Api.verify_iap("fake.receipt.jws", "gem_60", "")
	_c(v.get("error", "") == "Apple verify status 21002" or v.get("success", false) != true, "verify_iap 伪造收据被服务端拒绝且被客户端安全解析", str(v).substr(0, 80))
	var orders: Array = await Api.my_orders(10)
	_c(orders.is_empty(), "my_orders 404/空 → 返回空数组不崩溃")

	print("[fault] SUMMARY pass=%d fail=%d" % [_pass, _fail])
	get_tree().quit(0 if _fail == 0 else 1)


func _one(i: int, out_r: Array) -> void:
	var r: Dictionary = await Api.request("GET", "/api/test/echo?i=%d" % i, null, false, 5.0)
	out_r.append([i, r])
