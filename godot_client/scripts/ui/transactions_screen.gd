## 交易记录（/shop/transactions）
##
## Flutter 版这页合并「服务端流水 + 本地事件流」。不接服务端后，本地把每一次
## 金币/钻石进出都记进 Meta.txns（购买卡牌、开包、兑换、对局奖励、任务/成就/关卡），
## 页面照原版给 近 3 天 / 近 1 月 / 全部 三档，并按当前语言渲染类型名。
extends ScreenBase

const PERIODS := [
	[3, "txn.period_3", "Last 3 days"],
	[30, "txn.period_30", "Last month"],
	[0, "txn.period_all", "All"],
]

var _days: int = 3
var _list_box: VBoxContainer


## 源端 transactions_screen.dart:118 有 AdBannerSlot。
func _init() -> void:
	wants_banner = true


func _build() -> void:
	content.add_child(topbar(Locale.t("txn.title", {}, "Transactions"), "shop"))

	var head := UI.hbox(10)
	head.add_child(UI.title(Locale.t("txn.title", {}, "Transactions"), UI.FS_H2, UI.GOLD))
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


func _fill() -> void:
	for child in _list_box.get_children():
		child.queue_free()
	var rows := Meta.transactions(_days)
	if rows.is_empty():
		_list_box.add_child(UI.label(Locale.t("txn.empty", {}, "No transactions yet"),
				UI.FS_BODY, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
		return
	for t in rows:
		_list_box.add_child(_row(t))


func _row(t: Dictionary) -> Control:
	var panel := UI.panel(Color("#151c28"), 8, UI.LINE)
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