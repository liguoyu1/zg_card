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


## 源端 transactions_screen.dart:118 有 AdBannerSlot。
func _init() -> void:
	wants_banner = true


func _build() -> void:
	content.add_child(topbar(Locale.t("txn.title", {}, "Transactions"), "shop"))

	var head := UI.hbox(10)
	var balance := UI.label("%s %d · %s %d" % [
			Locale.t("common.gold", {}, "Gold"), Meta.gold,
			Locale.t("shop.gem", {}, "Gems"), Meta.gems],
			UI.FS_SMALL, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_RIGHT)
	balance.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(balance)
	content.add_child(head)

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
	# 服务端流水异步拉取，回来后只重填列表，不重建整页（避免滚动位置丢失）。
	_load_server_rows()


func _fill() -> void:
	for child in _list_box.get_children():
		child.queue_free()
	var rows := _merged_rows()
	if rows.is_empty():
		_list_box.add_child(UI.empty_state("records",
				Locale.t("txn.empty", {}, "No transactions yet"),
				Locale.t("txn.empty_hint", {}, "Purchases and rewards will show up here")))
		return
	for t in rows:
		_list_box.add_child(_row(t))

## 拉服务端流水后刷新列表。服务端是充值金额的唯一真相，拉不到时退回本地记录，
## 但绝不推算金额。
func _load_server_rows() -> void:
	var res: Array = []
	if Api.player_id != "":
		res = await Api.transactions(_days)
	_server_rows = res
	if is_inside_tree():
		_fill()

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
	# 一旦拿到服务端数据，充值类条目就不再采用本地记录（金额会被推算污染）。
	for t in Meta.transactions(_days):
		if not t is Dictionary:
			continue
		var kind := str(t.get("kind", ""))
		if seen_platform and kind.contains("xsolla"):
			continue
		out.append(t)
	out.sort_custom(func(a, b) -> bool:
		return str(a.get("at", "")) > str(b.get("at", "")))
	return out

func _kind_from_type(txn_type: String, detail: String) -> String:
	if txn_type.contains("gem"):
		return "earn_gems"
	if txn_type.contains("gold"):
		return "earn_gold"
	return "earn_gems" if detail.contains("钻石") else "earn_gold"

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
