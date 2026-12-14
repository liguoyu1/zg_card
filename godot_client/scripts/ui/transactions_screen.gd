## 交易记录（/shop/transactions）
##
## Flutter 版这页合并「服务端流水 + 本地事件流」。本地把每一次金币/钻石进出
## 记进 Meta.txns（购买卡牌、开包、兑换、对局奖励、任务/成就/关卡），
## 页面照原版给 近 3 天 / 近 1 月 / 全部 三档，并按当前语言渲染类型名。
##
## 充值（Xsolla）金额只能来自服务端流水：
## 曾经的实现只读 Meta.txns，本地并没有真实的充值金额，于是用「服务端余额 -
## 本地余额」倒推一个差额塞进条目里，界面上就出现了 +972 / +492 这种编造的数字
## （真实是 +72 / +420）。钱数是账本，不能推算，必须用服务端记下的 amount。
extends ScreenBase

const PERIODS := [
	[3, "txn.period_3", "Last 3 days"],
	[30, "txn.period_30", "Last month"],
	[0, "txn.period_all", "All"],
]

var _days: int = 3
var _list_box: VBoxContainer
## 服务端流水缓存。非空时优先用它，本地 Meta.txns 只补充服务端没有的本地事件。
var _server_rows: Array = []
## 充值订单缓存（含 pending / failed），全字段来自 /api/payment/my-orders。
var _orders: Array = []
## 服务端权威余额，只用于这一页显示。绝不调用 Meta.sync_balance_from_server：
## 那个函数会写一条 balance_sync 流水，把「换设备/旧存档」的陈年差额记成
## 一笔假的收支（界面上出现过 gem_correction -10288），正是要消除的假数字。
var _server_gold: int = -1
var _server_gems: int = -1
var _balance_label: Label


## 源端 transactions_screen.dart:118 有 AdBannerSlot。
func _init() -> void:
	wants_banner = true


func _build() -> void:
	content.add_child(topbar(Locale.t("txn.title", {}, "Transactions"), "shop"))

	var head := UI.hbox(10)
	_balance_label = UI.label("", UI.FS_SMALL, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_RIGHT)
	_balance_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_balance_label)
	content.add_child(head)
	_refresh_balance_label()

	var chips := UI.hbox(8)
	for p in PERIODS:
		var days: int = p[0]
		var b := UI.button(Locale.t(str(p[1]), {}, str(p[2])), UI.FS_SMALL)
		b.custom_minimum_size = Vector2(0, 38)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if _days == days:
			b.add_theme_stylebox_override("normal", UI.stylebox(Color(UI.GOLD, 0.25), 8, UI.GOLD, 1, 10))
			b.add_theme_color_override("font_color", UI.GOLD)
		b.pressed.connect(func() -> void:
			_days = days
			_rebuild())
		chips.add_child(b)
	content.add_child(chips)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list_box = UI.vbox(4)
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list_box)
	content.add_child(scroll)

	_fill()
	# 服务端流水与订单异步拉取，回来后只重填列表，不重建整页（避免滚动位置丢失）。
	_load_server_rows()
	_load_orders()
	_load_server_balance()


func _fill() -> void:
	for child in _list_box.get_children():
		child.queue_free()
	var rows := _merged_rows()
	if rows.is_empty():
		_list_box.add_child(UI.empty_state("records",
				Locale.t("txn.empty", {}, "No transactions yet"),
				Locale.t("txn.empty_hint", {}, "Purchases and rewards will show up here")))
	else:
		for t in rows:
			_list_box.add_child(_row(t))
	_fill_orders()


## 充值订单区块。
##
## 为什么要在流水之外单列一块：流水只记「到账成功」的钱，订单才是完整的账本，
## 包含 pending（已付款通知还没到）和 failed（没这个商品 / 下单失败）的单。
## 玩家报「充了钱没到账」时，能查到的正是这一块。
## 字段按「尽可能全面」的要求给全：订单号、SKU、金额、状态、创建时间、
## Xsolla 交易号、失败原因，另外附上发票号和是否沙盒环境。
func _fill_orders() -> void:
	if _orders.is_empty():
		return
	_list_box.add_child(UI.vspace(12))
	_list_box.add_child(UI.hsep(1, UI.LINE))
	_list_box.add_child(UI.vspace(8))
	var head := UI.hbox(8)
	var title := UI.label(Locale.t("txn.orders", {}, "Top-up orders"), UI.FS_SMALL, UI.GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(UI.label(Locale.t("txn.order_count", {}, "%d orders") % _orders.size(),
			UI.FS_TINY, UI.TEXT_DIM))
	_list_box.add_child(head)
	for o in _orders:
		_list_box.add_child(_order_card(o))


func _order_card(o: Dictionary) -> Control:
	var panel := UI.panel(UI.SIDE, 8, UI.LINE)
	var box := UI.vbox(4)
	panel.add_child(box)

	# 第一行：状态 + SKU + 金额
	var line1 := UI.hbox(10)
	var status := str(o.get("status", ""))
	var badge_text := _status_text(status)
	var badge := UI.label(badge_text, UI.FS_TINY, _status_color(status))
	badge.custom_minimum_size = Vector2(64, 0)
	line1.add_child(badge)

	var sku := str(o.get("sku", ""))
	if sku == "":
		sku = "-"
	var sku_label := UI.label(sku, UI.FS_SMALL, UI.TEXT)
	sku_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line1.add_child(sku_label)

	var amount := float(o.get("amount", 0.0))
	var currency := str(o.get("currency", "USD"))
	var amount_label := UI.label("$%s %s · %d %s" % [
			"%.2f" % amount, currency,
			int(o.get("gems", 0)), Locale.t("shop.gem", {}, "Gems")],
			UI.FS_SMALL, UI.TEXT)
	amount_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	line1.add_child(amount_label)
	box.add_child(line1)

	# 第二行：创建时间 + 沙盒标记
	var line2 := UI.hbox(10)
	var at := UI.label(_iso_to_local(str(o.get("createdAt", ""))), UI.FS_TINY, UI.TEXT_DIM)
	line2.add_child(at)
	if bool(o.get("sandbox", false)):
		var sb := UI.label(Locale.t("txn.sandbox", {}, "Sandbox"), UI.FS_TINY, UI.GOLD_DIM)
		sb.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		line2.add_child(sb)
	box.add_child(line2)

	# 第三行起：逐条列出标识信息，全量可查
	var order_id := str(o.get("id", ""))
	if order_id != "":
		box.add_child(_kv(Locale.t("txn.order_id", {}, "Order ID"), order_id))
	var invoice := str(o.get("invoiceId", ""))
	if invoice != "":
		box.add_child(_kv(Locale.t("txn.invoice_id", {}, "Invoice ID"), invoice))
	var txn := str(o.get("transactionId", ""))
	if txn != "":
		box.add_child(_kv(Locale.t("txn.transaction_id", {}, "Transaction ID"), txn))
	var note := str(o.get("note", ""))
	if note != "":
		box.add_child(_kv(Locale.t("txn.fail_reason", {}, "Reason"), note, UI.BLOOD))
	return panel


func _kv(k: String, v: String, color: Color = UI.TEXT_DIM) -> Control:
	var row := UI.hbox(10)
	var key := UI.label(k, UI.FS_TINY, UI.TEXT_DIM)
	key.custom_minimum_size = Vector2(110, 0)
	row.add_child(key)
	var val := UI.label(v, UI.FS_TINY, color)
	val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	val.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(val)
	return row


func _status_text(status: String) -> String:
	match status:
		"paid": return Locale.t("txn.status_paid", {}, "Paid")
		"pending": return Locale.t("txn.status_pending", {}, "Pending")
		"failed": return Locale.t("txn.status_failed", {}, "Failed")
		_: return status


func _status_color(status: String) -> Color:
	match status:
		"paid": return UI.OK_GREEN
		"pending": return UI.GOLD
		"failed": return UI.BLOOD
		_: return UI.TEXT_DIM

## 拉服务端流水后刷新列表。服务端是充值金额的唯一真相，拉不到时退回本地记录，
## 但绝不推算金额。
func _load_server_rows() -> void:
	var res: Array = []
	if Api.player_id != "":
		res = await Api.transactions(_days)
	_server_rows = res
	if is_inside_tree():
		_fill()


## 订单数量少、变动慢，一次拉 50 条即可覆盖对账需要。
func _load_orders() -> void:
	var res: Array = []
	if Api.player_id != "":
		res = await Api.my_orders(50)
	_orders = res
	if is_inside_tree():
		_fill()


## 余额优先显示服务端权威值；拉不到（离线/未登录）才退回本地存档，
## 退回时也不写任何账本，页面只负责显示。
func _load_server_balance() -> void:
	if Api.player_id != "":
		var res := await Api.balance()
		if res is Dictionary and not res.is_empty():
			_server_gold = int(res.get("gold", -1))
			_server_gems = int(res.get("gems", -1))
	if is_inside_tree():
		_refresh_balance_label()


func _refresh_balance_label() -> void:
	if _balance_label == null or not is_instance_valid(_balance_label):
		return
	var gold := _server_gold if _server_gold >= 0 else Meta.gold
	var gems := _server_gems if _server_gems >= 0 else Meta.gems
	_balance_label.text = "%s %d · %s %d" % [
		Locale.t("common.gold", {}, "Gold"), gold,
		Locale.t("shop.gem", {}, "Gems"), gems]

## 服务端流水（充值等平台事件）+ 本地流水（对局奖励、任务、开包等本地事件）。
## reason：服务端流水里充值条目的 detail 就是 "Xsolla购买"，
## 本地那条同样事件的记录金额可能是错的，所以充值事件一律只认服务端。
func _merged_rows() -> Array:
	var out: Array = []
	var seen_platform := false
	for r in _server_rows:
		if not r is Dictionary:
			continue
		var d: Dictionary = r
		var plat := str(d.get("platform", ""))
		if plat == "":
			continue
		seen_platform = true
		out.append({
			"kind": _kind_from_type(str(d.get("type", "")), str(d.get("detail", ""))),
			"amount": int(d.get("amount", 0)),
			"currency": "gold" if str(d.get("currency", "gem")) == "gold" else "gem",
			"item": str(d.get("sku", "")) if d.get("sku") != null else "",
			"at": _iso_to_local(str(d.get("createdAt", ""))),
		})
	# 本地事件流：只补服务端流水覆盖不到的部分。
	#
	# 服务端 /api/balance/transactions 已经是全量权威账本，钻石和金币的进出
	# 它都记了（消费是 spend_gems + detail='hero:H_Z003' 这种）。本地 Meta.txns
	# 记的是同一个动作的业务视角（hero_purchase）。两边都显示，玩家就会看到
	# 「购买武将 -1000」和「消耗钻石 -1000」并排两条 —— 同一笔钱花了两次。
	#
	# 所以拿到服务端数据后，凡是服务端也会记的类型（钻石/金币收支、充值）都不再
	# 采用本地副本；只保留服务端账本里没有的纯本地事件。
	for t in Meta.transactions(_days):
		if not t is Dictionary:
			continue
		if seen_platform and _server_covers(str(t.get("kind", ""))):
			continue
		out.append(t)
	out.sort_custom(func(a, b) -> bool:
		return str(a.get("at", "")) > str(b.get("at", "")))
	return out

## 本地条目是否已经被服务端账本覆盖。
## 服务端 /balance/transactions 会记所有钻石/金币收支（买武将、买卡、兑换、
## disenchant、打卡、对局奖励…），本地 Meta.txns 记的是同一个动作的业务名，
## 两边都显示就成了「购买武将 -1000」和「消耗钻石 -1000」两条重复账。
## 拿到服务端数据后，凡是动过 gem/gold 的本地条目都让位给服务端。
func _server_covers(kind: String) -> bool:
	if kind.contains("xsolla"):
		return true
	# 这些是纯本地 UI 事件，服务端账本里没有对应记录
	if kind in ["balance_sync", "gem_correction"]:
		return false
	return true


## 服务端 type 形如 earn_gems / spend_gems / earn_gold / spend_gold，
## 直接映射回同名的文案键。之前一律当 earn，负数条目也写「Gems earned」。
func _kind_from_type(txn_type: String, detail: String) -> String:
	var currency := "gold" if txn_type.contains("gold") else "gem"
	if txn_type.contains("spend"):
		return "spend_gold" if currency == "gold" else "spend_gems"
	if txn_type.contains("earn"):
		return "earn_gold" if currency == "gold" else "earn_gems"
	return ("earn_gold" if detail.contains("金币") else "earn_gems")

## 服务端时间戳是 UTC ISO（...Z），本地记录用系统本地时间字符串，
## 两者要能放在一起排序和显示。
func _iso_to_local(iso: String) -> String:
	if iso == "":
		return ""
	var unix := Time.get_unix_time_from_datetime_string(iso.replace("Z", ""))
	var tz := Time.get_time_zone_from_system()
	var offset := int(tz.get("bias", 0)) * 60
	var dt := Time.get_datetime_dict_from_unix_time(int(unix) + offset)
	return "%04d-%02d-%02dT%02d:%02d:%02d" % [
		dt["year"], dt["month"], dt["day"], dt["hour"], dt["minute"], dt["second"]]


func _row(t: Dictionary) -> Control:
	var panel := UI.panel(UI.SIDE, 8, UI.LINE)
	var h := UI.hbox(12)
	panel.add_child(h)

	var kind := str(t.get("kind", "earn_gold"))
	var amount := int(t.get("amount", 0))
	var currency := str(t.get("currency", "gold"))
	var item := str(t.get("item", ""))

	var title := UI.label(Locale.t("txn.%s" % kind, {}, kind), UI.FS_SMALL, UI.TEXT)
	title.custom_minimum_size = Vector2(200, 0)
	h.add_child(title)

	var detail := ""
	if item != "" and Database.has_card(item):
		var tmpl := Database.template(item)
		detail = Locale.card_name(tmpl) if tmpl != null else item
	elif item == "pack":
		detail = Locale.t("shop.pack_title", {}, "Card pack")
	elif item != "":
		detail = Locale.t("txn.item_%s" % item, {}, "")
	var detail_label := UI.label(detail, UI.FS_TINY, UI.TEXT_DIM)
	detail_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	h.add_child(detail_label)

	var sign := "+" if amount > 0 else ""
	var color := UI.OK_GREEN if amount >= 0 else UI.BLOOD
	var amount_label := UI.label("%s%d %s" % [sign, amount, Locale.t(
			"common.gold" if currency == "gold" else "shop.gem",
			{}, "Gold" if currency == "gold" else "Gems")], UI.FS_SMALL, color)
	amount_label.custom_minimum_size = Vector2(150, 0)
	amount_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(amount_label)

	var at := UI.label(str(t.get("at", "")), UI.FS_TINY, UI.TEXT_DIM)
	at.custom_minimum_size = Vector2(160, 0)
	at.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(at)
	return panel


func _rebuild() -> void:
	for child in content.get_children():
		child.queue_free()
	await get_tree().process_frame
	_build()
