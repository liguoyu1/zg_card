## 支付通道：按平台分流。
##
##   Web / Android  → Xsolla（POST /api/payment/create-token 拿支付页地址，系统浏览器打开，
##                    支付完成后轮询 /api/balance/get/<id> 等 webhook 入账）
##   iOS            → App Store 内购（StoreKit）。原生侧是 ios_native/StoreKitBridge.m，
##                    由 tools/patch_ios_project.py 注入 Xcode 工程的 App target，
##                    GDScript 通过 scripts/net/storekit_bridge.gd 与它文件通信。
##                    拿到收据后 POST /api/balance/verify-iap 交服务端校验并发放钻石
##                    （transactionId 幂等），客户端绝不在本地凭空加余额。
##
## 与 Flutter 源端 lib/domain/services/purchase_service.dart 保持同一套语义：
## 购买成功 = 收据已被服务端核销并到账，不是「支付页打开了」。
extends Node

const Bridge := preload("res://scripts/net/storekit_bridge.gd")

signal gems_granted(count: int, channel: String)
signal failed(reason: String)
## Web 支付窗口给了结果：商店页据此立刻去问服务端这笔单子的结果
signal pay_window_closed(invoice: String, status: String)

## 是否正有一笔 Xsolla 支付在新窗口里进行（关窗回调据此判断该不该对账）
var _paying_now := false

## 轮询服务端余额的次数与间隔（源端 6 次 × 2.5s）
const POLL_TIMES := 6
const POLL_WAIT := 2.5


func channel() -> String:
	if OS.has_feature("ios"):
		return "ios"
	return "xsolla"


func channel_name() -> String:
	return "App Store" if channel() == "ios" else "Xsolla"


func supports_gems() -> bool:
	# iOS 有原生 StoreKit 桥、其他平台走 Xsolla，两种都能买
	return true


## StoreKit 桥是否就绪（iOS 上原生代码已编译进 App）
func has_storekit() -> bool:
	return Bridge.available()


## 购买一档钻石。
##   iOS：发 StoreKit 请求 → 拿收据 → 服务端核销 → 入账，返回 {ok, gained, channel}
##   其他：打开 Xsolla 支付页，返回 {ok, url, pending}
func buy_gems(sku: String) -> Dictionary:
	var tier := ShopDefs.tier_of(sku)
	if tier.is_empty():
		return {"ok": false, "reason": "sku"}

	if channel() == "ios":
		return await _buy_ios(sku)

	# Xsolla：要登录态 + JWT，匿名设备账号也能买
	if not Api.has_account():
		return {"ok": false, "reason": "login"}
	# 这里刻意不再用本地 email 做前置判断：账号邮箱以服务端为准。
	# 本地 account.json 可能是旧缓存（换过账号、绑过又解绑），拿它挡单会出现
	# 「库里明明有邮箱、客户端却一直弹需要注册」。服务端 /payment/create-token
	# 会自己校验 email，缺了会返回 "Registered email account required"，
	# 下面按错误码映射成 need_account，安全性没有放松。
	# F3：一次性 nonce 在发起支付前生成——它只存本地存档，不发给别人；
	# 支付回跳页会原样带回来，mfPayReturn/postMessage 通知必须带同一个值
	# 才算可信（伪造通知拿不到它）。
	var nonce := _new_pay_nonce()
	var res := await Api.create_payment_token(sku, nonce)
	if res.is_empty() or str(res.get("url", "")) == "":
		# 把服务端拒绝原因映射成玩家可行动的提示，而不是永远一句「购买失败」。
		var err := str(res.get("error", ""))
		var low := err.to_lower()
		if low.contains("registered email") or low.contains("绑定邮箱"):
			# 线下本地 account.json 可能残留旧邮箱，但服务端该账号并未绑定邮箱：
			# 以服务端判定为准，引导去绑定邮箱/换已注册账号，而不是让玩家反复点。
			return {"ok": false, "reason": "need_account", "error": err}
		if low.contains("unauthorized") or low.contains("invalid token"):
			return {"ok": false, "reason": "login", "error": err}
		return {"ok": false, "reason": "gateway", "error": err}
	var url := str(res["url"])
	# 落盘「这次支付从什么时候开始」，作为对账兜底：
	# 万一支付窗口被拦、玩家又在别的窗口付了款，回来还能凭它查一次结果。
	SaveData.set_pending_payment(
			int(Time.get_unix_time_from_system() * 1000), sku, str(res.get("orderId", "")), nonce)
	if AppConfig.is_web:
		# Web 开独立窗口，游戏原地不动。同页跳转会把整个游戏重启一遍，
		# 牌局、当前页面、未提交的操作全丢——那是设计缺陷，不是可接受的交互。
		_paying_now = true
		_install_pay_return_hook()
		Api.web_redirect(url)
	else:
		# Android：跳系统浏览器。
		#
		# 移动端没有「独立窗口」这回事，一定是切走再切回来。所以不能靠窗口句柄，
		# 只能靠 App 回到前台这个事件去对账——玩家付完款关掉浏览器切回来，
		# 我们立刻查订单，把它变成「切回来就看到钻石」。
		#
		# 这里不开新线程也不等待：OS.shell_open 是即时的，付完款的过程全在浏览器里。
		_paying_now = true
		if not Router.open_external(url):
			OS.shell_open(url)
	return {"ok": true, "channel": "xsolla", "url": url, "pending": true}


func _new_pay_nonce() -> String:
	var bytes := PackedByteArray()
	bytes.resize(12)
	for i in bytes.size():
		bytes[i] = randi() % 256
	return bytes.hex_encode()


## iOS 内购全流程。任一环节失败都返回明确 reason，商店页据此给不同提示：
##   cancelled    用户自己取消（不报错，静默回到商店）
##   storekit_missing  原生桥不可用（本机不是 iOS 构建）
##   product      商品在 App Store Connect 没配好
##   receipt      交易成功但收据为空
##   verify       服务端校验没过
##   login        还没登录，无法把钻石记到账号上
func _buy_ios(sku: String) -> Dictionary:
	if not has_storekit():
		return {"ok": false, "reason": "storekit_missing"}
	# 这里只要求「有账号 token」，不要 email 前置：App Store 内购入账靠 playerId
	# （服务端 verify-iap 只认 odID + 收据），与邮箱是否绑定无关。之前用
	# has_paid_account()（token + email 都要）会出现「设备账号未绑邮箱就点不动充值」，
	# 和 Android 侧已修掉的那个前置判断是同一类 bug。
	if not Api.has_account():
		return {"ok": false, "reason": "need_account"}

	var purchase := await Bridge.buy(sku)
	if not bool(purchase.get("ok", false)):
		var why := str(purchase.get("reason", "failed"))
		if why == "cancelled":
			return {"ok": false, "reason": "cancelled"}
		if why == "receipt":
			if _is_local_store_test(purchase):
				return _grant_local(sku)
			failed.emit("receipt")
			return {"ok": false, "reason": "receipt"}
		if why == "unavailable":
			return {"ok": false, "reason": "storekit_missing"}
		if why == "timeout":
			return {"ok": false, "reason": "timeout"}
		# 商品不存在 / 支付被禁：错误正文里通常带 "product"，转成 product 分支
		var err := str(purchase.get("error", "")).to_lower()
		if err.contains("product"):
			return {"ok": false, "reason": "product"}
		return {"ok": false, "reason": "generic", "error": err}

	var verified := await Api.verify_iap(str(purchase["receipt"]), str(purchase["productId"]),
			str(purchase.get("transactionId", "")))
	if not bool(verified.get("success", false)):
		# Xcode StoreKit 本地配置（Run 时挂 .storekit）没有 Apple 交易号，
		# 收据也不是 Apple 签发的，verifyReceipt 必然失败——只在 Debug 包里本地发放，
		# 正式包（非 Debug）永远以服务端核销为准。
		if _is_local_store_test(purchase):
			return _grant_local(sku)
		failed.emit("verify")
		return {"ok": false, "reason": "verify"}

	var gained := int(verified.get("gained", 0))
	if gained > 0:
		Meta.grant_gems(gained, "ios")
		gems_granted.emit(gained, "ios")
	elif not bool(verified.get("alreadyProcessed", false)):
		# 服务端没给增量也没标记重复：以服务端余额为准补差
		gained = await poll_balance()
	return {"ok": true, "channel": "ios", "gained": gained}


## 是否 Xcode 本地 StoreKit 配置（StoreKit Testing）产生的交易：
## 这类交易 transactionIdentifier 为 nil（原生侧落成空串），且收据不是 Apple 签发。
func _is_local_store_test(purchase: Dictionary) -> bool:
	if not OS.is_debug_build():
		return false
	var tx := str(purchase.get("transactionId", ""))
	return tx == "" or tx == "0"


## Debug + 本地 StoreKit 配置下按档位直接发放（真机联调用，不扣款、不到服务端）
func _grant_local(sku: String) -> Dictionary:
	var tier := ShopDefs.tier_of(sku)
	var total := ShopDefs.gem_total(int(tier.get("gems", 0)), "ios")
	Meta.grant_gems(total, "ios")
	gems_granted.emit(total, "ios")
	print("[iap] 本地 StoreKit 测试交易：%s → +%d 钻石（Xcode .storekit 配置，未真实扣款）"
			% [sku, total])
	return {"ok": true, "channel": "ios", "gained": total, "local_sandbox": true}


## 支付回来后由商店页调用：等 webhook 把钻石记到服务端，再把差额补进本地
## 监听前后台切换：Android 上付款期间 App 会被切到后台，
## 回到前台这一步是唯一可靠的「该对账了」的信号。
##
## 只处理移动端：Web 靠支付窗口的 closed 轮询，两套机制不重叠。
## 用 NOTIFICATION_APPLICATION_FOCUS_IN 而不是 WM_WINDOW_FOCUS_IN ——
## 后者在桌面端每次窗口聚焦都会触发，会把对账逻辑打成噪音。
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN and not AppConfig.is_web:
		on_app_resumed()

## App 从后台回到前台（Android 上就是从浏览器切回来）。
##
## 移动端付款流程是：点购买 → shell_open 起浏览器 → 付款 → 关浏览器 → 切回 App。
## 回来时没有任何回调告诉我们「刚才那笔成了没」，只能靠这个前台事件触发对账。
##
## 只认「确实有一笔支付在等结果」的情况（_paying_now 或存档里有 pending 单），
## 否则普通切前后台也会去查订单，白白打请求。
func on_app_resumed() -> void:
	if not _paying_now and SaveData.pending_payment().is_empty():
		return
	_paying_now = false
	pay_window_closed.emit("", "")

## 新窗口支付：注册 window.mfPayReturn，让浏览器在支付页关掉时回调进来。
##
## 支付页现在开在独立窗口，游戏原地不动——但这也意味着「页面重载后靠 URL 参数
## 恢复」那套彻底用不上了，必须由主窗口自己发现「窗口关了，该对账了」。
## 只在 Web 上装，且只装一次；非 Web 平台打开的是系统浏览器，本来就走轮询。
var _pay_return_hook: Variant = null

func _install_pay_return_hook() -> void:
	if not OS.has_feature("web") or _pay_return_hook != null:
		return
	if not Engine.has_singleton("JavaScriptBridge"):
		return
	var js := Engine.get_singleton("JavaScriptBridge")
	# F3：postMessage origin 白名单。消息只接受「游戏站点自己」的
	# pay-return 页发来的；其它任何页面（包括伪造页）直接丢弃。
	var game_origin: Variant = JavaScriptBridge.eval("window.location.origin", true)
	var allowed := [
		str(game_origin),
		"https://wscard.games", "https://www.wscard.games",
	]
	var allowed_js := JSON.stringify(allowed)
	# 回调带参：pay-return 页会把 invoice 和 status 传进来，用来直接定位订单。
	# 之前这里丢掉了参数，只能靠存档里的时间戳盲查。
	_pay_return_hook = js.call("create_callback", func(args: Array) -> void:
		var inv := str(args[0]) if args.size() > 0 else ""
		var st := str(args[1]) if args.size() > 1 else ""
		var nc := str(args[2]) if args.size() > 2 else ""
		_on_pay_window_closed(inv, st, nc))
	# 先放一个占位，真正的函数引用随后覆盖它。占位的作用是让支付窗口
	# 在极早期（Godot 还没初始化完）调过来时不会抛异常。
	js.call("eval", "window.mfPayReturn = window.mfPayReturn || function(){ return true; };", false)
	js.get_interface("window").set("mfPayReturn", _pay_return_hook)
	# 支付窗口里的 pay-return 页用 postMessage 通知（COOP 隔离下 opener 直接调用会失效），
	# 这里挂个监听把消息转进来。两条路都留着，哪条通都能收到。
	js.call("eval", """
		if (!window.__zgPayMsgBound) {
			window.__zgPayMsgBound = true;
			var __zgAllowedOrigins = %ALLOWED%;
			window.addEventListener('message', function(ev){
				if (__zgAllowedOrigins.indexOf(ev.origin) === -1) return;
				var d = ev.data;
				if (!d || d.source !== 'zgcard-pay') return;
				try {
					if (window.mfPayReturn) window.mfPayReturn(d.invoice || '', d.status || '', d.nonce || '');
				} catch (e) {}
			});
		}
	""".replace("%ALLOWED%", allowed_js), false)

## 支付窗口给了结果（或只是关掉了）。
##
## 不能再用 _paying_now 当闸门：页面一旦重载，这个内存标志就是 false，
## 信号永远发不出去，于是「数据库有钻、界面不动」。
## 改成看存档里有没有待结算单——那是落盘的，重载后依然在。
func _on_pay_window_closed(invoice: String = "", status: String = "", nonce: String = "") -> void:
	var pending := not SaveData.pending_payment().is_empty()
	# F3：nonce 校验。存档里有 nonce 而通知没带/带错 → 一律当伪造处理，
	# 不触发对账（对账只认服务端，不认消息本身，所以这里丢了也不影响真单）。
	var want := str(SaveData.pending_payment().get("nonce", ""))
	if want != "" and nonce != want:
		return
	if not _paying_now and not pending:
		return
	_paying_now = false
	pay_window_closed.emit(invoice, status)

func poll_balance() -> int:
	if not Api.has_account():
		return 0
	var before := Meta.gems
	for i in POLL_TIMES:
		# 第一轮立刻查：多数情况下服务端早就入账了，没必要先干等 2.5 秒。
		# 之后才按间隔重试，给还没落库的那部分留时间。
		if i > 0:
			await get_tree().create_timer(POLL_WAIT).timeout
		var b := await Api.balance()
		if b.is_empty():
			continue
		var server := int(b.get("gems", 0))
		if server != Meta.gems:
			# 一律对齐服务端，不做「服务端 - 本地」的差额加法。
			# 本地余额可能长期落后（换设备/清缓存），差额加过去会把整份
			# 历史余额算成本次到账。
			var gain := Meta.sync_balance_from_server(server, channel(), "sync")
			if gain > 0:
				gems_granted.emit(gain, channel())
			return gain
	var after := Meta.gems
	return maxi(0, after - before)


## 原生侧回传结果的兼容入口（历史上插件是 push 式回调）。
## 现在改成拉取式（Bridge.buy 自己等结果），这里保留给「回调里带完整 payload」的场景。
func handle_storekit_result(payload: Dictionary) -> Dictionary:
	var st := str(payload.get("status", "ok"))
	if st == "no_receipt":
		failed.emit("receipt")
		return {"ok": false, "reason": "receipt"}
	if st == "verify_failed":
		failed.emit("verify")
		return {"ok": false, "reason": "verify"}
	var receipt := str(payload.get("receipt", ""))
	if receipt != "":
		var verified := await Api.verify_iap(receipt, str(payload.get("productId", "")),
				str(payload.get("transactionId", "")))
		if not bool(verified.get("success", false)):
			failed.emit("verify")
			return {"ok": false, "reason": "verify"}
		var got := int(verified.get("gained", 0))
		if got > 0:
			Meta.grant_gems(got, "ios")
			gems_granted.emit(got, "ios")
		return {"ok": true, "channel": "ios", "gained": got}
	var gain: int = await poll_balance()
	if gain > 0:
		gems_granted.emit(gain, channel())
	return {"ok": true, "channel": "ios", "gained": gain}


## 恢复购买（源端 `PurchaseService.restorePurchases`）。
##
## iOS 换机或重装后，App Store 里已经付过、但本地没有记录的订单需要重新校验：
## 原生侧调 SKPaymentQueue.restoreCompletedTransactions 把历史交易全捞回来，
## 这里逐条交服务端核销（服务端幂等，已发过的不会重复发）。
## 返回成功核销到的钻石总数；非 iOS 返回 0，调用方据此提示「无可恢复订单」。
func restore_purchases() -> int:
	if channel() != "ios" or not has_storekit():
		return 0
	var list := await Bridge.restore()
	if list.is_empty():
		return 0
	var total := 0
	for item in list:
		if not item is Dictionary:
			continue
		var row: Dictionary = item
		var receipt := str(row.get("receipt", ""))
		if receipt == "":
			continue
		var verified := await Api.verify_iap(receipt, str(row.get("productId", "")),
				str(row.get("transactionId", "")))
		if not bool(verified.get("success", false)):
			continue
		total += int(verified.get("gained", 0))
	if total > 0:
		Meta.grant_gems(total, "ios")
		gems_granted.emit(total, "ios")
	return total

## 支付跳转回来后结算：问服务端「发起支付那一刻之后，有没有 Xsolla 入账」。
##
## 服务端 webhook 是异步的，玩家跳回来的瞬间往往还没入账，所以这里要等一会儿，
## 但也不能一直等——真正超时就留给玩家一个「处理中」的交代，而不是卡着不放。
## 返回 {gained, settled}：settled=false 表示还没查到，订单可能仍在路上。
const SETTLE_TIMES := 8
const SETTLE_WAIT := 1.5

func settle_pending_payment() -> Dictionary:
	var pend := SaveData.pending_payment()
	if pend.is_empty():
		return {}
	var after := int(pend.get("at", 0))
	if after <= 0:
		SaveData.clear_pending_payment()
		return {}
	var gained := 0
	var settled := false
	for i in SETTLE_TIMES:
		var r := await Api.payment_recent(after)
		if bool(r.get("credited", false)):
			settled = true
			# 服务端已经入账，本地**直接对齐到服务端余额**，不再做差额叠加。
			#
			# 之前是 grant_gems(服务端余额 - 本地余额)。看着像「只补差额」，
			# 其实隐含假设「本地余额是准的、只差这一次充值」。这个假设不成立：
			# 换设备、清缓存、测试补贴都会让本地余额远低于服务端，
			# 一补就把整份历史余额算成本次到账（玩家看到「充 600 到账 11321」）。
			# 余额的真相只有一个，就是服务端那个数。
			var server := await Api.balance()
			if server.has("gems"):
				gained = Meta.sync_balance_from_server(int(server["gems"]), "xsolla", "payment")
			break
		await get_tree().create_timer(SETTLE_WAIT).timeout
	if settled:
		# 状态机（F3）：服务端已确认入账 → SETTLED → 才允许 close 清盘。
		SaveData.mark_payment_settled()
		SaveData.clear_pending_payment()
	else:
		# 查询失败/未入账 = 未知：不清盘（SEC-01/SEC-14），标记 paid_unsettled，
		# 留给「刷新订单」手动入口或下次回店时再查。
		SaveData.mark_payment_paid_unsettled()
	return {"gained": gained, "settled": settled}
