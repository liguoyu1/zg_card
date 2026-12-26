## 商店：钻石充值 → 金币兑换 → 英雄直购 → 卡牌直购。
##
## 与 Flutter 源端 shop_screen.dart 对齐：
##   · 没有任何概率卡包，英雄和卡牌都是明码直购（用户明确要的就是这个）
##   · 卡价 = 稀有度基准 + 身材/关键词加成，再 ×1.5；钻石价 = ceil(金币价 / 50)
##   · 英雄价见 ShopDefs.HERO_BASE（源端表值 ×2）
##   · 钻石五档 60/300/600/1500/3000；金币兑换 20→1000 / 100→5000 / 200→10000
##
## 支付按平台分流（见 scripts/net/iap.gd）：
##   Web / Android → Xsolla 支付页，回调后轮询服务端余额入账
##   iOS → App Store 内购（StoreKit），未接插件时如实提示，不伪造成功
extends ScreenBase

## 已拥有商品的置灰系数。与 Flutter 版一致（商店里 Opacity(0.5) + onTap 置空），
## 灰但不隐形 —— 玩家要能看清自己买到了什么。
const OWNED_DIM := Color(0.78, 0.78, 0.78)

const RARITY_FILTERS := ["all", "common", "rare", "epic", "legendary"]

var _rarity: String = "all"
var _list_box: VBoxContainer
var _currency: Label
var _overlay: CanvasLayer = null
var _purchasing := false


func _build() -> void:
	var bar := topbar(Locale.t("home.shop", {}, "Shop"), "menu")
	# 战令入口放商店：首页只留基础玩法，付费轨跟充值/兑换在同一屏更好找
	var bp := UI.pill_button(Locale.t("bp.title", {}, "Battle Pass"), UI.FS_SMALL)
	bp.custom_minimum_size = Vector2(120, 40)
	bp.pressed.connect(func() -> void: Router.go("battle_pass"))
	var ledger := UI.pill_button(Locale.t("txn.title", {}, "Transactions"), UI.FS_SMALL)
	ledger.custom_minimum_size = Vector2(120, 40)
	ledger.pressed.connect(func() -> void: Router.go("transactions"))
	var checkin := UI.pill_button(Locale.t("shop.checkin", {}, "Daily Check-in"), UI.FS_SMALL)
	checkin.custom_minimum_size = Vector2(140, 40)
	checkin.pressed.connect(func() -> void: _claim_checkin(checkin))
	if narrow():
		# 窄屏：返回+标题单独一行，三个入口均分第二行。
		# 挤在标题行里时，130+130+150 的固定最小宽把整页内容撑到 688，
		# 而竖屏画布只有 540 —— 顶栏右侧按钮和右边一列商品全部跑到屏幕外。
		content.add_child(bar)
		var entries := UI.hbox(8)
		for b in [bp, ledger, checkin]:
			var btn: Button = b
			btn.custom_minimum_size = Vector2(0, 44)
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			entries.add_child(btn)
		content.add_child(entries)
	else:
		bar.add_child(bp)
		bar.add_child(ledger)
		bar.add_child(checkin)
		content.add_child(bar)

	var head := UI.hbox(12)
	_currency = UI.label("", UI.FS_H3, UI.TEXT)
	_currency.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_currency)
	# 支付渠道贴在余额右边，玩家一眼知道这台机器会走哪个通道
	var chan := UI.label("", UI.FS_SMALL, UI.TEXT_DIM)
	chan.text = "%s · %s" % [Locale.t("shop.pay_channel", {}, "Payment"),
			Iap.channel_name()]
	head.add_child(chan)
	content.add_child(head)
	_refresh_currency()

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(scroll)
	_list_box = UI.vbox(18)
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list_box)

	Meta.currency_changed.connect(func(_g: int, _m: int, _d: int) -> void: _refresh_currency())
	# 原生内购异步回调失败时（收据缺失 / 校验没过）也走同一套提示，不必等买家返回商店页
	Iap.failed.connect(_on_purchase_failed)
	# 支付窗口关掉时自动对账：玩家在独立窗口里付完款、关掉窗口，
	# 主窗口这边要立刻发现并给出结论，而不是等他自己再点一次商店。
	Iap.pay_window_closed.connect(_on_pay_window_closed)
	_rebuild_body()
	_settle_pending_payment()

	# F3：常驻「刷新订单」手动入口。有在途订单时（含伪造 cancel 场景）
	# 玩家随时可以手动再对一次账，不依赖自动回跳通知。
	if not SaveData.pending_payment().is_empty():
		var refresh := UI.ghost_button(Locale.t("shop.refresh_order", {}, "Refresh order status"),
				UI.FS_SMALL)
		refresh.custom_minimum_size = Vector2(0, 40)
		refresh.pressed.connect(func() -> void: _on_pay_window_closed())
		content.add_child(refresh)


## 支付窗口关闭 → 立刻去问服务端这笔单子成没成。
## 只问一次不够：Xsolla 的到账可能晚几秒，所以按间隔多试几次，
## 期间给「正在确认」的提示，避免玩家以为没反应。
func _on_pay_window_closed(invoice: String = "", status: String = "") -> void:
	if not is_inside_tree():
		return
	if status.contains("cancel") or status == "fail":
		# F3：取消通知只记录（cancel_noticed），不清盘——Web 上伪造
		# status=cancel 的消息不再能抹掉待结算单。清盘只认服务端终态。
		SaveData.notice_payment_cancel()
		toast(Locale.t("shop.pay_canceled", {}, "Payment canceled"))
		_rebuild_body()
		return

	toast(Locale.t("shop.settling", {}, "Checking your payment..."))
	var pend := SaveData.pending_payment()
	var order := str(pend.get("order", ""))
	var inv := invoice if not invoice.is_empty() else str(pend.get("invoice", ""))
	if not inv.is_empty():
		SaveData.set_pending_invoice(inv)

	# 余额是真相：只要服务端已经加钻，界面就必须立刻跟上。
	# 所以不管订单状态查不查得到，每一轮都先把余额拉一次——
	# 查单可能因为订单记录没落库而查不到，但钱到了就是到了。
	# 到账结算的唯一原则：**本地余额一律以服务端为准，绝不自己推算差额**。
	#
	# 曾经的写法把 order-status 返回的 gems 当成本次到账数，减掉本地余额算「补多少」。
	# 但那个字段是订单应到账钻数（如 900），而本地余额可能因为测试补贴、
	# 别的设备消费等原因和服务端差很多 —— 一减就得出上万钻的假差额，
	# 直接灌进本地存档和交易记录，玩家看到「充 600 到账 11321」。
	#
	# 正确做法只有一条：轮询服务端余额，涨了就把本地对齐到服务端那个数。
	var before := Meta.gems
	var settled := false
	for i in 10:
		var server := await Api.balance()
		if not is_inside_tree():
			return
		var srv := int(server.get("gems", -1)) if server.has("gems") else -1
		if srv >= 0 and srv != before:
			# 服务端余额变了：本地直接对齐，到账数 = 服务端新值 - 本地旧值
			# 直接对齐服务端，不调 grant_gems（那是「加」，会造成双计）
			#
			# 记成「充值」还是「校准」取决于服务端有没有这笔充值流水：
			# 余额变了不等于这笔充值到账了（也可能只是本地之前落后）。
			# 不确认就直接记充值，就是「充 600 却显示 +320 钻石充值」的成因。
			var credited := false
			if not inv.is_empty() or not order.is_empty():
				var st: Dictionary = await Api.payment_order_status(inv, order)
				credited = bool(st.get("credited", false))
			if not credited:
				var after := int(pend.get("at", 0))
				if after > 0:
					var rec: Dictionary = await Api.payment_recent(after)
					credited = bool(rec.get("credited", false))
			Meta.sync_balance_from_server(srv, Iap.channel(), "payment" if credited else "sync")
			settled = true
			break
		# 余额还没动，再问订单状态确认是否已付款
		if not inv.is_empty() or not order.is_empty():
			var r := await Api.payment_order_status(inv, order)
			if str(r.get("status", "")) == "failed":
				break
			# status=paid 说明服务端已入账，下一轮余额查询就会看到，继续等即可
		# 第一轮立即查，之后间隔等 webhook 落库
		await get_tree().create_timer(2.0).timeout
		if not is_inside_tree():
			return

	if settled:
		# 服务端确认入账 → SETTLED → close 放行
		SaveData.mark_payment_settled()
		SaveData.clear_pending_payment()
	else:
		# 未知/未到账：保单不清（SEC-01/14），状态标 paid_unsettled，
		# 「刷新订单」入口继续可用
		SaveData.mark_payment_paid_unsettled()
	_refresh_currency()
	_rebuild_body()
	_show_payment_result((Meta.gems - before) if settled else 0)

## 从 Xsolla 支付页跳回来时，整个页面是重新加载的，进的是启动屏 → 主菜单。
## 存档里留着发起支付时的时间戳，这里把它换成结果：
##   · 已入账 → 补上差额、刷新余额、明确告知成功
##   · 还没入账 → 如实说「处理中」，不谎报成功也不谎报失败
## 无论哪种都留在商店页，不让玩家付完钱还得自己再点回商店。
func _settle_pending_payment() -> void:
	# Xsolla 跳回来时 URL 上带的 status 比存档时间戳更可信，先认它。
	# 两者都没有就是玩家自己点进商店，什么都不用结算。
	var ret := SaveData.take_payment_return()
	var has_ret := not ret.is_empty()
	if SaveData.pending_payment().is_empty() and not has_ret:
		return
	# Xsolla 明确说取消了：别再装作处理中，直接告诉玩家没扣钱。
	var st := str(ret.get("status", "")).to_lower()
	if st.contains("cancel"):
		# F3：URL status 不迁移状态、不清盘（伪造参数/重放都无副作用）。
		SaveData.notice_payment_cancel()
		toast(Locale.t("shop.pay_canceled", {}, "Payment canceled, nothing was charged"))
		return
	toast(Locale.t("shop.settling", {}, "Checking your payment..."))
	var res := await Iap.settle_pending_payment()
	_refresh_currency()
	_rebuild_body()
	if bool(res.get("settled", false)):
		_show_payment_result(int(res.get("gained", 0)))
	elif not res.is_empty():
		_show_payment_result(0)


func _on_purchase_failed(reason: String) -> void:
	match reason:
		"receipt":
			toast(Locale.t("shop.buy_failed_receipt", {}, "Purchase failed: receipt missing"))
		"verify":
			toast(Locale.t("shop.buy_failed_verify", {},
					"Payment went through but verification failed — please contact support"))
		_:
			toast(Locale.t("shop.buy_failed", {}, "Purchase failed"))


func _refresh_currency() -> void:
	if _currency == null:
		return
	# 与首页对齐：只显示金币 / 钻石两种货币
	_currency.text = "%s %d    %s %d" % [
		Locale.t("common.gold", {}, "Gold"), Meta.gold,
		Locale.t("common.gem", {}, "Diamonds"), Meta.gems]


func _rebuild_body() -> void:
	if _list_box == null:
		return
	for c in _list_box.get_children():
		c.queue_free()
	_build_gems()
	_build_gold_exchange()
	_build_heroes()
	_build_cardbacks()
	_build_cards()
	_build_restore()


# ── 恢复购买（源端置底的 restore_purchases）─────────────────
#
# 源端在商店最底部放「恢复购买记录」：iOS 换机/重装后，把已经付过钱但没入账的
# 记录重新向 App Store 校验。Godot 侧 StoreKit 还没接，所以这里照实提示不可用，
# 而不是把一个按不动的按钮藏起来——商店页少这一项，审核会直接问。
func _build_restore() -> void:
	_list_box.add_child(UI.vspace(10))
	var btn := UI.ghost_button(Locale.t("shop.restore_purchases", {}, "Restore purchases"),
			UI.FS_SMALL)
	btn.custom_minimum_size = Vector2(0, 44)
	btn.pressed.connect(_on_restore_purchases)
	_list_box.add_child(btn)


func _on_restore_purchases() -> void:
	if not Iap.has_storekit():
		toast(Locale.t("shop.storekit_missing", {},
				"App Store in-app purchase is not wired on this build yet"))
		return
	toast(Locale.t("shop.restoring", {}, "Restoring purchases..."))
	var got: int = await Iap.restore_purchases()
	if got > 0:
		toast(Locale.t("shop.restore_success", {"gems": str(got)}, "Restored"))
		_refresh_currency()
	else:
		toast(Locale.t("shop.restore_failed", {}, "Restore failed"))


# ── 卡背（对手手牌展示的那一面）────────────────────────────

func _build_cardbacks() -> void:
	_list_box.add_child(UI.section(Locale.t("shop.card_backs", {}, "Card backs")))
	_list_box.add_child(UI.label(Locale.t("shop.card_backs_hint", {},
			"The back of your hand — your opponent sees it every match."),
			UI.FS_TINY, UI.TEXT_DIM))
	# GridContainer 的列宽随内容走，8 个卡背会宽窄不齐、还挤成 6+2 两行。
	# 改成等分一行：铺满内容宽度，每格同宽。
	var grid := UI.auto_grid(120, 8, 12)
	for id in CardBackDefs.ids():
		var item := _cardback_item(str(id))
		item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(item)
	_list_box.add_child(grid)


func _cardback_item(id: String) -> Control:
	var owned := Meta.has_cardback(id)
	var equipped := Meta.cardback == id
	var holder := UI.panel(UI.CARD_BG, 10, UI.GOLD if equipped else UI.LINE)
	var v := UI.vbox(6)
	holder.add_child(v)
	var view := CardBackView.new()
	view.setup(id, Vector2(92, 126))
	if owned and not equipped:
		# 已买到的卡背：卡面置灰，「使用」按钮保持原样可点
		view.modulate = OWNED_DIM
	view.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(view)
	v.add_child(UI.label(CardBackDefs.display_name(id), UI.FS_SMALL,
			UI.GOLD if equipped else UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER))

	var foot := UI.hbox(6)
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	if equipped:
		foot.add_child(UI.label(Locale.t("shop.card_back_equipped", {}, "In use"),
				UI.FS_TINY, UI.OK_GREEN))
	elif owned:
		var use := UI.button(Locale.t("shop.card_back_use", {}, "Use"), UI.FS_TINY)
		use.custom_minimum_size = Vector2(84, 38)
		use.pressed.connect(func() -> void:
			Meta.equip_cardback(id)
			toast(Locale.t("shop.card_back_equipped", {}, "In use"))
			_rebuild_body())
		foot.add_child(use)
	else:
		var sp := CardBackDefs.spec(id)
		var g := int(sp["gold"])
		var gm := int(sp["gems"])
		var buy := UI.button("%s %d" % [Locale.t("common.gold", {}, "Gold"), g], UI.FS_TINY)
		buy.custom_minimum_size = Vector2(0, 38)
		buy.pressed.connect(func() -> void:
			_ask_currency(id, g, gm, func(cur: String) -> void: _buy_cardback(id, cur)))
		foot.add_child(buy)
	v.add_child(foot)
	return holder


func _buy_cardback(id: String, currency: String) -> void:
	var res: Dictionary = await Meta.buy_cardback(id, currency)
	if bool(res.get("ok", false)):
		_reward_sfx()
		Meta.equip_cardback(id)
		toast(Locale.t("shop.purchase_success_name",
				{"name": CardBackDefs.display_name(id)}, "Purchased"))
	else:
		_toast_purchase_failure(res)
	_refresh_currency()
	_rebuild_body()


# ── 钻石充值（IAP / Xsolla）───────────────────────────────

func _build_gems() -> void:
	_list_box.add_child(UI.section(Locale.t("shop.gems_title", {}, "Gems")))

	# 自适应列数：宽屏 5 列等分，窄屏自动落成 2 列。
	# 原来用 HBox 横排 5 档，在 720 逻辑宽的手机基准下总宽超过一屏，
	# 右侧 1500/3000 两档直接被切掉、点不到。
	var grid := UI.auto_grid(170, 5, 12)
	var chan := Iap.channel()
	var tier_idx := -1
	for tier in ShopDefs.GEM_TIERS:
		tier_idx += 1
		var gems := int(tier["gems"])
		var bonus := ShopDefs.gem_bonus(gems, chan)
		var card := UI.card(14)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		# 档位视觉递进：1500/3000 两档金边（只做观感分级，不改价格/赠送规则）
		if tier_idx >= 3:
			card.add_theme_stylebox_override("panel",
					UI.stylebox(UI.PANEL, UI.R_LG, Color(UI.GOLD, 0.55), 1, 14))
		var box := UI.vbox(6)
		card.add_child(box)
		var gem_num := UI.title("%d" % gems, UI.FS_H2, UI.GOLD)
		gem_num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(gem_num)
		box.add_child(UI.label(Locale.t("common.gem", {}, "Diamonds"), UI.FS_TINY, UI.TEXT_DIM,
				HORIZONTAL_ALIGNMENT_CENTER))
		if bonus > 0:
			box.add_child(UI.label("+%d %s" % [bonus, Locale.t("shop.bonus", {}, "Bonus")],
					UI.FS_SMALL, UI.OK_GREEN, HORIZONTAL_ALIGNMENT_CENTER))
		else:
			box.add_child(UI.label(" ", UI.FS_SMALL, UI.TEXT_DIM))
		# 一屏只有价格档位，不能 5 个 L1 青铜牌并列：用普通 L3 次级按钮
		var btn := UI.button(ShopDefs.usd_text(float(tier["usd"])), UI.FS_BODY)
		btn.custom_minimum_size = Vector2(0, 46)
		var sku := str(tier["sku"])
		btn.pressed.connect(func() -> void: _on_buy_gems(sku))
		box.add_child(btn)
		if not Iap.supports_gems():
			btn.disabled = true
		grid.add_child(card)
	_list_box.add_child(grid)

	if not Iap.supports_gems():
		_list_box.add_child(UI.label(
				Locale.t("shop.storekit_missing", {},
						"App Store in-app purchase is not wired on this build yet"),
				UI.FS_SMALL, UI.BLOOD))


func _on_buy_gems(sku: String) -> void:
	if _purchasing:
		return
	_purchasing = true
	var res: Dictionary = await Iap.buy_gems(sku)
	_purchasing = false
	match str(res.get("reason", "")):
		"login":
			# 源端 _requireLogin：弹窗讲清「购买前需要登录」，按钮直达登录页
			_prompt_account(Locale.t("shop.need_login_title", {}, "Sign-in required"),
					Locale.t("shop.need_login_desc", {}, "Sign in or register before buying"))
		"need_account":
			# 源端 _requirePaidAccount：游客不能买钻石，要邮箱注册账号
			_prompt_account(Locale.t("shop.need_account_title", {}, "Account required"),
					Locale.t("shop.need_account_desc", {},
							"Guest accounts cannot buy gems — register with a valid email"))
		"receipt":
			toast(Locale.t("shop.buy_failed_receipt", {}, "Purchase failed: receipt missing"))
		"verify":
			toast(Locale.t("shop.buy_failed_verify", {},
					"Payment went through but verification failed — please contact support"))
		"gateway":
			toast(Locale.t("shop.buy_failed", {}, "Purchase failed"))
		"storekit_missing":
			toast(Locale.t("shop.storekit_missing", {},
					"App Store in-app purchase is not wired on this build yet"))
		"cancelled":
			# 用户自己点了取消：不弹错误，静默留在商店
			pass
		"timeout":
			toast(Locale.t("shop.buy_timeout", {},
					"No response from App Store — the order may still settle, check your balance later"))
		"product":
			toast(Locale.t("shop.buy_failed_product", {},
					"Product not available in App Store Connect"))
		_:
			if bool(res.get("ok", false)):
				if str(res.get("channel", "")) == "ios":
					# 内购：收据已由服务端核销，钻石已到账，直接给结果弹窗
					_refresh_currency()
					_show_payment_result(int(res.get("gained", 0)))
					return
				toast(Locale.t("shop.payment_opened", {},
						"Payment page opened — gems arrive after the receipt is confirmed"))
				if str(res.get("channel", "")) == "xsolla":
					# 桌面端用系统浏览器开支付页，本进程还活着，可以就地等结果。
					# Web 走的是同页跳转，这行执行不到——那边靠页面重载后
					# _settle_pending_payment() 从存档里捡回来，见本文件 _build 末尾。
					var got: int = await Iap.poll_balance()
					if got > 0:
						# 服务端确认到账 → SETTLED → 才允许清盘（F3 唯一 close）
						SaveData.mark_payment_settled()
						SaveData.clear_pending_payment()
					else:
						# 查到但没到账 = 未知：保单不清（SEC-01/14）
						SaveData.mark_payment_paid_unsettled()
					if got > 0:
						_refresh_currency()
					_show_payment_result(got)


## 支付结果弹窗（源端 AlertDialog）：只有「成功 / 处理中」两态，绝不误报失败。
## 未确认入账时挂两个出口：平台申请售后 + 联系客服（category=payment）。
func _show_payment_result(gained: int) -> void:
	var ok := gained > 0
	var title := Locale.t("shop.xsolla_success", {}, "Purchase complete") if ok \
			else Locale.t("shop.xsolla_pending", {}, "Payment processing")
	var desc := Locale.t("shop.xsolla_success_desc", {},
			"Gems credited — check your balance") if ok \
			else Locale.t("shop.xsolla_pending_desc", {},
					"Order is being settled; gems arrive automatically after settlement")
	_close_overlay()
	var layer := _make_overlay(title)
	var body: VBoxContainer = layer.get_meta("body")
	var d := UI.label(desc, UI.FS_SMALL, UI.TEXT_DIM)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.custom_minimum_size = Vector2(480, 0)
	body.add_child(d)
	body.add_child(UI.vspace(4))
	var row := UI.hbox(10)
	row.alignment = BoxContainer.ALIGNMENT_END
	if not ok:
		var sale := UI.button(Locale.t("shop.after_sales", {}, "Request refund"), UI.FS_SMALL)
		sale.add_theme_color_override("font_color", UI.BLOOD)
		sale.pressed.connect(_open_after_sales)
		row.add_child(sale)
		var support := UI.button(Locale.t("home.contact_support", {}, "Contact support"), UI.FS_SMALL)
		support.pressed.connect(func() -> void:
			_close_overlay()
			_support_dialog("payment"))
		row.add_child(support)
	var done := UI.primary_button(Locale.t("ok", {}, "OK"))
	done.custom_minimum_size = Vector2(120, 42)
	done.pressed.connect(_close_overlay)
	row.add_child(done)
	body.add_child(row)


## 账号提示弹窗（源端 _promptAccount）：取消 / 登录注册，两者都关闭弹窗。
## 源端这里永远返回 false —— 点完跳登录页，付款流程这一轮就结束。
func _prompt_account(title_text: String, desc_text: String) -> void:
	_close_overlay()
	var layer := _make_overlay(title_text)
	var body: VBoxContainer = layer.get_meta("body")
	var d := UI.label(desc_text, UI.FS_SMALL, UI.TEXT_DIM)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.custom_minimum_size = Vector2(460, 0)
	body.add_child(d)
	body.add_child(UI.vspace(4))
	var row := UI.hbox(10)
	row.alignment = BoxContainer.ALIGNMENT_END
	var cancel := UI.button(Locale.t("shop.cancel", {}, "Cancel"), UI.FS_SMALL)
	cancel.pressed.connect(_close_overlay)
	row.add_child(cancel)
	var go := UI.primary_button(Locale.t("shop.login_register", {}, "Sign in / Register"))
	go.custom_minimum_size = Vector2(160, 42)
	go.pressed.connect(func() -> void:
		_close_overlay()
		Router.go("account"))
	row.add_child(go)
	body.add_child(row)


## 售后：Apple 支付问题走 reportaproblem，其余走 Xsolla 帮助中心（同源端）
func _open_after_sales() -> void:
	var url := "https://reportaproblem.apple.com" if Iap.channel() == "ios" \
			else "https://help.xsolla.com"
	if not Router.open_external(url):
		OS.shell_open(url)


## 商店内客服：与主页同一个接口，只是带上 category=payment 便于服务端分流
func _support_dialog(category: String) -> void:
	if not Api.has_account():
		toast(Locale.t("home.login_first_support", {}, "Sign in to contact support"))
		return
	_close_overlay()
	var layer := _make_overlay(Locale.t("support.title", {}, "Contact support"))
	var body: VBoxContainer = layer.get_meta("body")
	var msg := TextEdit.new()
	msg.custom_minimum_size = Vector2(460, 120)
	msg.placeholder_text = Locale.t("support.message_hint", {}, "Describe your issue")
	msg.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	body.add_child(msg)
	var contact := LineEdit.new()
	contact.placeholder_text = Locale.t("support.contact_hint", {}, "Contact (optional)")
	body.add_child(contact)
	var row := UI.hbox(10)
	row.alignment = BoxContainer.ALIGNMENT_END
	var cancel := UI.button(Locale.t("common.cancel", {}, "Cancel"), UI.FS_SMALL)
	cancel.pressed.connect(_close_overlay)
	row.add_child(cancel)
	var submit := UI.button(Locale.t("support.submit", {}, "Submit"), UI.FS_SMALL)
	submit.pressed.connect(func() -> void:
		var text := msg.text.strip_edges()
		if text == "":
			toast(Locale.t("support.message_hint", {}, "Message required"))
			return
		submit.disabled = true
		var res: Dictionary = await Api.support_ticket(text, contact.text.strip_edges(), category)
		if bool(res.get("ok", false)):
			toast(Locale.t("support.sent", {}, "Submitted"))
			_close_overlay()
		else:
			submit.disabled = false
			toast(Locale.t("support.fail", {}, "Submit failed")))
	row.add_child(submit)
	body.add_child(row)


# ── 钻石换金币 ─────────────────────────────────────────────

func _build_gold_exchange() -> void:
	_list_box.add_child(UI.section(Locale.t("shop.gold_title", {}, "Gold")))
	var row := UI.auto_grid(190, 3, 12)
	for tier in ShopDefs.GOLD_EXCHANGE:
		var gems_cost := int(tier["gems"])
		var gold_gain := int(tier["gold"])
		# 内边距给足：14 的时候按钮几乎顶到卡片描边，两层边框贴成双线
		var card := UI.card(18)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var box := UI.vbox(10)
		card.add_child(box)
		var gold_num := UI.title("%d %s" % [gold_gain, Locale.t("common.gold", {}, "Gold")],
				UI.FS_H3, UI.GOLD)
		gold_num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(gold_num)
		# 只标"每 100 金币的钻石单价"，用来横向比较三档划不划算。
		# 原来写「钻石 20 换 1000 金币」，和标题、按钮重复了三遍同一件事。
		var per100 := float(gems_cost) * 100.0 / float(maxi(gold_gain, 1))
		box.add_child(UI.label(Locale.t("shop.exchange_rate", {
				"gems": "%.1f" % per100}, ""),
				UI.FS_TINY, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
		var btn := UI.button("%s %d" % [Locale.t("common.gem", {}, "Diamonds"), gems_cost])
		btn.custom_minimum_size = Vector2(0, 42)
		btn.pressed.connect(func() -> void:
			# 兑换要落服务端账本，是 async 的，必须 await 再刷新余额，
			# 否则界面拿到的还是旧 gems/gold，看起来像「点了没反应」。
			if await Meta.exchange_gold(gems_cost, gold_gain):
				toast("+%d %s" % [gold_gain, Locale.t("common.gold", {}, "Gold")])
			else:
				toast(Locale.t("shop.gems_insufficient_short", {}, "Not enough gems"))
			_refresh_currency())
		box.add_child(btn)
		row.add_child(card)
	_list_box.add_child(row)


# ── 英雄直购 ───────────────────────────────────────────────

func _build_heroes() -> void:
	# 源端每 8 小时只挂 4 个英雄（_heroShopCache 为周期种子），不是全量目录
	var head := UI.section(Locale.t("shop.hero_shop", {}, "Heroes"))
	_list_box.add_child(head)
	_list_box.add_child(UI.label(
			Locale.t("shop.hero_shop_refresh", {"code": ShopDefs.cycle_code()},
					"Refreshes every cycle · batch %s" % ShopDefs.cycle_code()),
			UI.FS_TINY, UI.TEXT_DIM))
	# 每批固定 4 个英雄：宽屏 4 列，窄屏自动 2 列
	var grid := UI.auto_grid(170, ShopDefs.CYCLE_HERO_COUNT, 12)
	var heroes := ShopDefs.cycle_pick(Database.all_heroes(),
			ShopDefs.CYCLE_HERO_COUNT, ShopDefs.cycle_seed() + 1)
	for h in heroes:
		var owned := Meta.hero_unlocked(h.id)
		var card := UI.card(10)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var box := UI.vbox(4)
		card.add_child(box)

		# 立绘是 341×512 的全身竖图。原来定高 150 又用 COVERED 强制填满，
		# 等于把上下各裁掉一半——玩家看到的是一直截到腰的半身像。
		# 改成按 2:3 定高并 contain，整张立绘完整落在卡内。
		var art := TextureRect.new()
		var tex := Database.hero_texture(h.id)
		if tex != null:
			art.texture = tex
		var art_w := 260.0
		var art_h := art_w * 512.0 / 341.0
		art.custom_minimum_size = Vector2(0, 168)
		art.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.clip_contents = true
		box.add_child(art)

		box.add_child(UI.title(Locale.hero_name(h), UI.FS_BODY, UI.TEXT))
		box.add_child(UI.label("%s · %s" % [Locale.class_name_of(h.class_id),
				Locale.hero_kingdom(h)], UI.FS_TINY, UI.TEXT_DIM))

		if owned:
			card.modulate = OWNED_DIM
			box.add_child(UI.label(Locale.t("shop.owned", {}, "Owned"), UI.FS_SMALL, UI.OK_GREEN))
		else:
			var price := ShopDefs.hero_price(h.id)
			var gem := ShopDefs.hero_gem_price(h.id)
			# 点开是「金币 / 钻石」二选一的弹窗，入口按钮不能只写纯数字，
			# 更不能写死金币——那会让人以为只能花金币，实际两种都行。
			var btn := UI.button(Locale.t("shop.view_price", {}, "Buy"), UI.FS_SMALL)
			btn.custom_minimum_size = Vector2(0, 38)
			var hid: String = str(h.id)
			btn.pressed.connect(func() -> void: _ask_currency(hid, price, gem,
					func(cur: String) -> void: _do_buy_hero(hid, cur)))
			box.add_child(btn)
		grid.add_child(card)
	_list_box.add_child(grid)


## 购买失败时的提示：网络失败不能被说成「余额不足」。
## 真断网时 Meta 已经改成不发货，这里必须给出对的原因，
## 否则玩家以为钱不够，反复点还是买不到。
## 购买成功的统一反馈：声音 + 文案。
## assets/audio/sfx/gold.wav 打包在包里却从没被调用过 —— 花钱的瞬间静悄悄，
## 只有一行 toast，缺少「交易完成」的听觉确认。
func _reward_sfx() -> void:
	Audio.play_sfx("gold", 0.04)


func _toast_purchase_failure(res: Dictionary) -> void:
	match str(res.get("reason", "")):
		"network":
			toast(Locale.t("shop.buy_failed", {}, "Purchase failed"))
		"owned":
			toast(Locale.t("shop.owned", {}, "Owned"))
		_:
			toast(Locale.t("shop.insufficient", {}, "Not enough currency"))


func _do_buy_hero(hero_id: String, currency: String) -> void:
	var res: Dictionary = await Meta.buy_hero(hero_id, currency)
	if bool(res.get("ok", false)):
		_reward_sfx()
		var h := Database.hero(hero_id)
		toast(Locale.t("shop.purchase_success_name",
				{"name": Locale.hero_name(h) if h != null else hero_id},
				"Purchased"))
		check_achievements_safe()
	else:
		_toast_purchase_failure(res)
	_refresh_currency()
	_rebuild_body()


# ── 卡牌直购 ───────────────────────────────────────────────

func _build_cards() -> void:
	# 源端卡牌商店：从非普通卡里按 8 小时种子洗牌取 6 张。
	# 稀有度筛选是这批之外的事——源端没有筛选行，这里保留筛选只是让已轮到的卡好找，
	# 但候选池仍受「本批 6 张」限制，不会因为点筛选就放出全部卡。
	_list_box.add_child(UI.section(Locale.t("shop.card_shop", {}, "Cards")))
	_list_box.add_child(UI.label(
			Locale.t("shop.card_shop_refresh", {"code": ShopDefs.cycle_code()},
					"Refreshes every cycle · batch %s" % ShopDefs.cycle_code()),
			UI.FS_TINY, UI.TEXT_DIM))

	var pool: Array = []
	for c in Database.all_cards():
		if c.rarity != Enums.COMMON:
			pool.append(c)
	var batch := ShopDefs.cycle_pick(pool, ShopDefs.CYCLE_CARD_COUNT, ShopDefs.cycle_seed())

	var filter_row := UI.hbox(6)
	for r in RARITY_FILTERS:
		var b := UI.filter_chip(Locale.t("rarity.%s" % r, {}, r), _rarity == r)
		b.custom_minimum_size = Vector2(84, UI.touch_min_h(36))
		var key: String = r
		b.pressed.connect(func() -> void:
			_rarity = key
			_rebuild_body())
		filter_row.add_child(b)
	_list_box.add_child(filter_row)

	# 收藏展示台（参考《炉石传说》商店/收藏）：每张卡自带稀有度光晕、
	# 铸金包角与价格徽章底座，不再是一张裸卡下面挂一行小字。
	var grid := UI.auto_grid(160, ShopDefs.CYCLE_CARD_COUNT, 12)
	if batch.is_empty():
		_list_box.add_child(UI.label(Locale.t("shop.no_recommend", {}, "No cards this batch"),
				UI.FS_SMALL, UI.TEXT_DIM))
		return
	for c in batch:
		if _rarity != "all" and MetaDefs._rarity_key(c.rarity) != _rarity:
			continue
		var holder := _card_shop_tile(c)
		grid.add_child(holder)
	_list_box.add_child(grid)


## 单张卡牌商品：稀有度光晕 + 展示卡 + 底座价格徽章。
func _card_shop_tile(c: CardData) -> Control:
	var rarity_col := Enums.rarity_color(c.rarity)
	var owned := Meta.card_count(c.base_id) > 0

	var tile := PanelContainer.new()
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := UI.stylebox(UI.PANEL_DEEP, UI.R_LG, Color(rarity_col, 0.30), 1, 10)
	sb.shadow_color = Color(rarity_col.r, rarity_col.g, rarity_col.b, 0.16)
	sb.shadow_size = 14
	sb.shadow_offset = Vector2(0, 4)
	tile.add_theme_stylebox_override("panel", sb)

	var box := UI.vbox(8)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	tile.add_child(box)

	# 稀有度光带 + 分类标签
	var top := UI.hbox(6)
	var gem_mark := ColorRect.new()
	gem_mark.color = rarity_col
	gem_mark.custom_minimum_size = Vector2(8, 8)
	gem_mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(gem_mark)
	top.add_child(UI.label(Locale.rarity_name(c.rarity), UI.FS_TINY, rarity_col))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(sp)
	top.add_child(UI.label(Locale.class_name_of(c.owner), UI.FS_TINY, UI.TEXT_DIM))
	box.add_child(top)

	# 展示卡：带稀有度外辉的容器，hover 抬升
	var stage := _CardShowcase.new()
	stage.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	stage.rarity_tint = rarity_col
	var view := CardView.new()
	view.setup(c, "small")
	view.resize_to(Vector2(132, 186))
	if owned:
		view.modulate = OWNED_DIM
	else:
		view.clicked.connect(func(_uid: String) -> void: _confirm_buy(c))
	stage.add_child(view)
	box.add_child(stage)

	# 底座：卡名 + 价格徽章 / 已拥有
	box.add_child(UI.label(Locale.card_name(c), UI.FS_SMALL, UI.TEXT,
			HORIZONTAL_ALIGNMENT_CENTER))
	var foot := UI.hbox(6)
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	if owned:
		foot.add_child(UI.label(Locale.t("shop.owned", {}, "Owned"),
				UI.FS_SMALL, UI.OK_GREEN, HORIZONTAL_ALIGNMENT_CENTER))
	else:
		var price := MetaDefs.card_price(c)
		var buy := UI.pill_button("%s  %d" % [Locale.t("common.gold", {}, "Gold"), price],
				UI.FS_SMALL)
		buy.custom_minimum_size = Vector2(0, UI.touch_min_h(34))
		buy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		buy.pressed.connect(func() -> void: _confirm_buy(c))
		foot.add_child(buy)
	box.add_child(foot)
	return tile


## 展示台底光：按稀有度画柔和椭圆光晕与包角，卡面悬浮其上
class _CardShowcase extends Control:
	var rarity_tint: Color = UI.GOLD

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(148, 204)
		resized.connect(queue_redraw)

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		# 底部稀有度细光带（辉光由 tile StyleBoxFlat.shadow 提供，不再叠圆形光晕）
		draw_line(Vector2(14, size.y - 8), Vector2(size.x - 14, size.y - 8),
				Color(rarity_tint, 0.55), 1.6, true)
		# 四角包金
		var arm := 10.0
		var inset := 3.0
		for sx in [1.0, -1.0]:
			for sy in [1.0, -1.0]:
				var x := inset if sx > 0 else size.x - inset
				var y := inset if sy > 0 else size.y - inset
				draw_line(Vector2(x, y + sy * arm), Vector2(x, y),
						Color(rarity_tint, 0.75), 1.6, true)
				draw_line(Vector2(x, y), Vector2(x + sx * arm, y),
						Color(rarity_tint, 0.75), 1.6, true)


func _confirm_buy(card: CardData) -> void:
	# 双保险：卡面刚被买过（别的设备、或重建前的旧引用）就别再弹支付
	if Meta.card_count(card.base_id) > 0:
		toast(Locale.t("shop.owned", {}, "Owned"))
		_rebuild_body()
		return
	var price := MetaDefs.card_price(card)
	var gem := MetaDefs.gem_price(price)
	_ask_currency(card.base_id, price, gem,
			func(cur: String) -> void: _do_buy_card(card, cur))


func _do_buy_card(card: CardData, currency: String) -> void:
	var res: Dictionary = await Meta.buy_card(card.base_id, currency)
	if bool(res.get("ok", false)):
		_reward_sfx()
		toast(Locale.t("shop.purchase_success_name",
				{"name": Locale.card_name(card)}, "Purchased"))
	else:
		_toast_purchase_failure(res)
	_refresh_currency()
	_rebuild_body()


## 明码直购：金币 / 钻石二选一（源端 _chooseCurrency 的对应物）
func _ask_currency(asset_id: String, gold_price: int, gem_price: int,
		on_pick: Callable) -> void:
	if _overlay != null:
		_overlay.queue_free()
	var title_text := asset_id
	var card := Database.make_card(asset_id)
	if card != null:
		title_text = Locale.card_name(card)
	else:
		var h := Database.hero(asset_id)
		if h != null:
			title_text = Locale.hero_name(h)
		elif CardBackDefs.spec(asset_id)["id"] == asset_id:
			title_text = CardBackDefs.display_name(asset_id)
	var body: VBoxContainer = _make_overlay(title_text).get_meta("body")
	body.add_child(UI.label(Locale.t("shop.choose_payment", {}, "Choose payment"),
			UI.FS_SMALL, UI.TEXT_DIM))
	var row := UI.hbox(10)
	var gold_btn := UI.button("%s %d" % [Locale.t("common.gold", {}, "Gold"), gold_price])
	gold_btn.custom_minimum_size = Vector2(0, UI.touch_min_h(46))
	gold_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gold_btn.pressed.connect(func() -> void:
		_close_overlay()
		on_pick.call("gold"))
	var gem_btn := UI.button("%s %d" % [Locale.t("common.gem", {}, "Diamonds"), gem_price])
	gem_btn.custom_minimum_size = Vector2(0, UI.touch_min_h(46))
	gem_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gem_btn.pressed.connect(func() -> void:
		_close_overlay()
		on_pick.call("gem"))
	row.add_child(gold_btn)
	row.add_child(gem_btn)
	body.add_child(row)


# ── 杂项 ───────────────────────────────────────────────────

func check_achievements_safe() -> void:
	if Meta.has_method("check_achievements"):
		Meta.check_achievements()


func _claim_checkin(btn: Button) -> void:
	btn.disabled = true
	var res: Dictionary = await Api.checkin()
	if bool(res.get("success", false)):
		_reward_sfx()
		var gained := int(res.get("gold", 0)) + int(res.get("bonus", 0))
		# 服务端已经在 /api/checkin 里加了金币并写了流水，这里绝不能再
		# 本地加一次金币 —— 那会把同一笔奖励发两遍，本地金币虚高。
		# 用服务端返回的 goldTotal 做权威对齐；本地只记一条供离线查看。
		if res.has("goldTotal"):
			Meta.gold = int(res.get("goldTotal", Meta.gold))
			Meta.currency_changed.emit(Meta.gold, Meta.gems, Meta.dust)
			Meta.save_game()
		# 【SEC-08/RK-07】缺 goldTotal 时不本地 add_gold 兜底（造值通道已封）；
		# 服务端已入账，余额以下一次服务端对齐为准。
		Meta.log_txn("checkin", gained, "gold", "daily")
		btn.text = Locale.t("shop.checked_in", {}, "Checked in today")
		# 服务端重复签到返回 already:true / gold:0，之前照常 toast「+0 金币」，
		# 玩家会以为奖励发错了。分开提示。
		if bool(res.get("already", false)):
			toast(Locale.t("common.checkin_already", {}, "Already checked in today"))
		else:
			toast("+%d %s" % [gained, Locale.t("common.gold", {}, "Gold")])
	else:
		btn.disabled = false
		btn.text = Locale.t("shop.checkin", {}, "Daily Check-in")
		toast(Locale.t("matchmaking.error", {}, "Network unavailable"))


## 弹窗骨架：遮罩 + 居中面板。
##
## 两个坑都在这一个函数里，改之前踩过：
##   1. 忘了把 layer 记到 `_overlay`，`_close_overlay()` 永远 no-op —— 弹窗关不掉，
##      按钮点了没反应（账号提示弹窗就是这么「失灵」的）；
##   2. 曾经在 panel 之后又加了一层全屏透明 Button 用来「点空白关闭」。
##      CanvasLayer 里后加的节点在上层，那层按钮把弹窗内的按钮点击全吞了，
##      连「取消」都点不到。现在改成遮罩自己接点击：遮罩在 panel 之前，
##      panel 在上面正常吃事件，点空白才关。
func _make_overlay(title_text: String) -> CanvasLayer:
	_close_overlay()
	var layer := CanvasLayer.new()
	layer.layer = 90
	add_child(layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed:
			_close_overlay())
	layer.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_PASS
	layer.add_child(center)
	var panel := UI.dialog_panel(520.0)
	center.add_child(panel)
	var body := UI.vbox(14)
	panel.add_child(body)
	body.add_child(UI.title(title_text, UI.FS_H3, UI.GOLD))
	layer.set_meta("body", body)
	_overlay = layer
	return layer


func _close_overlay() -> void:
	if _overlay != null and is_instance_valid(_overlay):
		_overlay.queue_free()
	_overlay = null

## 选中态筛选按钮：三个状态都要覆盖。
## 只写 normal 时，鼠标悬停/按下会回落到主题默认样式，选中的高亮会「闪掉」，
## 同类按钮之间表现也不一致。
