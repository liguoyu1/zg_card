## 战令：30 级，每级经验 = 200 + (等级-1)×50，免费 / 高级两条奖励轨道。
##
## 经验来源与 Flutter 版一致：赢一局 +10，通关冒险首领 +30。
## 这一页要能自解释——写明战令是什么、经验从哪来、两条轨道差在哪，
## 以及哪些奖励类型目前还没有对应系统（卡背 / 皮肤），照实标「未开放」。
extends ScreenBase

const PREMIUM_GEMS := MetaDefs.BP_PREMIUM_GEMS
const COL_LV := 64.0
const COL_REWARD := 320.0
const COL_STATE := 150.0
## 还没有对应系统的奖励类型（发不出去），UI 上必须显式标注。
## 卡背已经有真实系统了，从这份名单里移除
const PENDING_TYPES := ["skin"]

var _track: VBoxContainer
var _head: VBoxContainer


func _build() -> void:
	content.add_child(topbar(Locale.t("bp.title", {}, "Battle Pass"), "menu"))
	_head = UI.vbox(10)
	content.add_child(_head)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# 奖励轨固定列宽合计 854px > 竖屏 540px，窄屏允许横向滚动到达奖励/状态列
	var narrow := get_viewport_rect().size.x < 760.0
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if narrow else ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(scroll)
	_track = UI.vbox(6)
	_track.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if narrow:
		_track.custom_minimum_size = Vector2(COL_LV + COL_REWARD * 2.0 + COL_STATE, 0)
	scroll.add_child(_track)

	Meta.battle_pass_changed.connect(_rebuild)
	_rebuild()


func _rebuild() -> void:
	if _track == null:
		return
	for c in _head.get_children():
		c.queue_free()
	for c in _track.get_children():
		c.queue_free()

	_head.add_child(_header_card())
	_track.add_child(_column_head())

	# 奖励轨道：每 5 级一行，免费 / 高级并排
	var levels := {}
	for r in MetaDefs.BP_REWARDS:
		var lv := int(r["level"])
		if not levels.has(lv):
			levels[lv] = {"free": {}, "premium": {}}
		levels[lv]["free" if bool(r["free"]) else "premium"] = r

	var sorted := levels.keys()
	sorted.sort()
	for lv in sorted:
		_track.add_child(_level_row(int(lv), levels[lv]))


## 顶部：等级 / 进度 / 解锁入口 + 三行说明，先回答「这是干什么的」
func _header_card() -> Control:
	var card := UI.bare(8)
	var v := UI.vbox(8)
	card.add_child(v)

	var row := UI.responsive_row(14)
	row.add_child(UI.title(Locale.t("bp.level", {"level": str(Meta.bp_level)},
			"Lv %d" % Meta.bp_level), UI.FS_H2, UI.GOLD))
	row.add_child(UI.label(Locale.t("battle_pass.xp_progress",
			{"xp": _fmt(Meta.bp_xp), "xpToNext": _fmt(Meta.bp_xp_to_next())},
			"XP: %s/%s" % [_fmt(Meta.bp_xp), _fmt(Meta.bp_xp_to_next())]),
			UI.FS_SMALL, UI.TEXT_DIM))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	if Meta.bp_premium:
		row.add_child(UI.label(Locale.t("bp.premium", {}, "Premium pass"), UI.FS_SMALL, UI.GOLD))
	else:
		# 未解锁时先标「免费轨」，再给解锁按钮（源端 bp.free / bp.unlock_premium 并列显示）
		row.add_child(UI.label(Locale.t("bp.free", {}, "Free"), UI.FS_SMALL, UI.TEXT_DIM))
		var unlock := UI.button("%s · %d❖" % [
				Locale.t("bp.unlock_premium", {}, "Unlock premium"), PREMIUM_GEMS], UI.FS_SMALL)
		unlock.custom_minimum_size = Vector2(0, 38)
		unlock.pressed.connect(_on_unlock_premium)
		row.add_child(unlock)
	v.add_child(row)

	# 三条说明：这是什么、经验怎么来、两条轨道差别
	v.add_child(UI.label(Locale.t("bp.intro", {},
			"Play matches to earn XP. Each level unlocks rewards on two tracks."),
			UI.FS_SMALL, UI.TEXT_DIM))
	v.add_child(UI.label(Locale.t("bp.xp_rule", {},
			"XP: win a match +10 · clear an adventure boss +30"),
			UI.FS_TINY, UI.TEXT_DIM))
	v.add_child(UI.label(Locale.t("bp.track_rule", {},
			"Free track: claimable at any time. Premium track: needs the premium pass."),
			UI.FS_TINY, UI.TEXT_DIM))

	var bar := ProgressBar.new()
	bar.min_value = 0
	bar.max_value = maxi(Meta.bp_xp_to_next(), 1)
	bar.value = Meta.bp_xp
	bar.custom_minimum_size = Vector2(0, 5)
	bar.show_percentage = false
	v.add_child(bar)
	return card


func _on_unlock_premium() -> void:
	if Meta.gems >= PREMIUM_GEMS:
		# 扣钻由 unlock_premium 内部完成（走服务端事务）。
		# 这里以前先自己 add_gems(-PREMIUM_GEMS)，再调 unlock_premium()，
		# 而后者内部又扣一次 —— 一次点击扣了双倍钻石。
		if await Meta.unlock_premium():
			toast(Locale.t("bp.premium", {}, "Premium"))
			_rebuild()
		else:
			toast(Locale.t("shop.gems_insufficient_short", {}, "Not enough gems"))
	else:
		toast(Locale.t("shop.gems_insufficient_short", {}, "Not enough gems"))


## 列头：等级 / 免费奖励 / 高级奖励 / 状态
func _column_head() -> Control:
	var row := UI.hbox(14)
	row.add_child(_fixed(UI.label("Lv", UI.FS_TINY, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER), COL_LV))
	row.add_child(_fixed(UI.label(Locale.t("bp.track_free", {}, "Free rewards"),
			UI.FS_TINY, UI.TEXT_DIM), COL_REWARD))
	row.add_child(_fixed(UI.label(Locale.t("bp.track_premium", {}, "Premium rewards"),
			UI.FS_TINY, UI.GOLD_DIM), COL_REWARD))
	row.add_child(_fixed(UI.label(Locale.t("bp.col_state", {}, "Status"),
			UI.FS_TINY, UI.TEXT_DIM), COL_STATE))
	return row


func _level_row(level: int, pair: Dictionary) -> Control:
	var reached := Meta.bp_level >= level
	var card := UI.panel(Color("#172030") if reached else UI.PANEL, 10,
			UI.GOLD_DIM if reached else UI.LINE)
	var row := UI.hbox(14)
	card.add_child(row)

	var lv_label := UI.label(str(level), UI.FS_H3, UI.GOLD if reached else UI.TEXT_DIM,
			HORIZONTAL_ALIGNMENT_CENTER)
	row.add_child(_fixed(lv_label, COL_LV))
	row.add_child(_fixed(_reward_cell(pair.get("free", {}), true), COL_REWARD))
	row.add_child(_fixed(_reward_cell(pair.get("premium", {}), false), COL_REWARD))
	row.add_child(_fixed(_state_cell(level, pair), COL_STATE))
	return card


func _fixed(c: Control, w: float) -> Control:
	c.custom_minimum_size = Vector2(w, 0)
	if c is Label:
		(c as Label).clip_text = true
	return c


func _reward_cell(reward: Dictionary, free: bool) -> Control:
	var box := UI.vbox(2)
	if reward.is_empty():
		box.add_child(UI.label("—", UI.FS_TINY, UI.TEXT_DIM))
		return box
	var pending := PENDING_TYPES.has(str(reward["type"]))
	box.add_child(UI.label(_reward_text(reward), UI.FS_SMALL,
			UI.TEXT_DIM if pending else (UI.TEXT if free else UI.GOLD)))
	if pending:
		# 卡背 / 皮肤目前没有对应系统，别让玩家以为领了就能用
		box.add_child(UI.label(Locale.t("bp.coming_soon", {}, "Not available yet"),
				UI.FS_TINY, UI.TEXT_DIM))
	return box


func _state_cell(level: int, pair: Dictionary) -> Control:
	var box := UI.hbox(6)
	var free_r: Dictionary = pair.get("free", {})
	var prem_r: Dictionary = pair.get("premium", {})
	var free_done := free_r.is_empty() or Meta.bp_claimed_free.has(level)
	var prem_ready := not prem_r.is_empty() and not Meta.bp_claimed_premium.has(level)
	var prem_done := prem_r.is_empty() or Meta.bp_claimed_premium.has(level)

	if free_done and prem_done:
		box.add_child(UI.label(Locale.t("bp.state_claimed", {}, "Claimed"),
				UI.FS_TINY, UI.OK_GREEN))
		return box
	if Meta.bp_level < level:
		box.add_child(UI.label(Locale.t("bp.state_locked",
				{"level": str(level)}, "Lv %d" % level), UI.FS_TINY, UI.TEXT_DIM))
		return box

	# 高级轨里的皮肤奖励还没对应系统：给「暂未开放」，不给可点的「领取」
	var prem_is_skin := not prem_r.is_empty() and str(prem_r.get("type", "")) == "skin"
	if prem_is_skin and free_done:
		box.add_child(UI.label(Locale.t("bp.coming_soon", {}, "Not available yet"),
				UI.FS_TINY, UI.TEXT_DIM))
		return box

	# 先领免费轨，再领高级轨
	var want_free := not free_done
	if want_free or (prem_ready and (Meta.bp_premium or not prem_ready)):
		var btn := UI.button(Locale.t("bp.claim", {}, "Claim"), UI.FS_TINY)
		btn.custom_minimum_size = Vector2(96, 38)
		btn.pressed.connect(func() -> void:
			var got := Meta.bp_claim(level, want_free)
			if not got.is_empty():
				toast(_reward_text(got))
				_rebuild())
		box.add_child(btn)
		return box
	if prem_ready and not Meta.bp_premium:
		box.add_child(UI.label(Locale.t("bp.need_premium", {}, "Premium only"),
				UI.FS_TINY, UI.TEXT_DIM))
	return box


func _reward_text(reward: Dictionary) -> String:
	var amount := int(reward.get("amount", 0))
	var amount_txt := _fmt(amount)
	match str(reward["type"]):
		"gold":
			return "+%s %s" % [amount_txt, Locale.t("common.gold", {}, "Gold")]
		"pack":
			return "%s ×%s" % [Locale.t("bp.reward_pack", {}, "Random card"), amount_txt]
		"cardback":
			var nm := str(reward.get("name", ""))
			return "%s ×%s%s" % [Locale.t("bp.reward_cardback", {}, "Card back"), amount_txt,
					"" if nm == "" else " · " + nm]
		"skin":
			var nm2 := str(reward.get("name", ""))
			return "%s ×%s%s" % [Locale.t("bp.reward_skin", {}, "Skin"), amount_txt,
					"" if nm2 == "" else " · " + nm2]
		_:
			return str(reward["type"])


## 数字加千分位：27750 写成一串容易看错位数
func _fmt(n: int) -> String:
	var s := str(n)
	if s.length() <= 3:
		return s
	var out := ""
	var count := 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = "," + out
	return out