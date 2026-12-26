## 首启教学（源端 lib/presentation/widgets/tutorial_overlay.dart）。
##
## 【UX-1 / GR-01 修复】旧版「点任意处即关闭并永久跳过」是首局流失的直接
## 原因：误触一下，3 文案键的"零操作教学"就再也不会出现。现在改为
## 3 步强制流程（欢迎 → 出牌 → 回合），每步只有按钮能前进；
## 只有走完最后一步（或显式点「跳过教学」）才置 tutorial_done。
## 设置页可重开（settings.replay_tutorial → tutorial_done=false）。
class_name TutorialOverlay
extends Control

signal closed

const FADE_IN := 0.42
## 首启这一屏是玩家看到的第一印象，给足版面：560 宽 + 加大字号与留白，
## 说明文字一行放得下，不用折成两行；手机上 Layout 会按安全宽度收敛。
const CARD_MAX_W := 560

var _step := 0


## 未看过引导时调用：挂到当前屏上并淡入；已看过直接返回 null。
static func maybe_show(parent: Control) -> TutorialOverlay:
	if Meta.tutorial_done:
		return null
	var ov := TutorialOverlay.new()
	parent.add_child(ov)
	Analytics.track("tutorial_show", {})
	return ov


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 200
	_build()
	# 淡入 + 上浮（对齐源端 AnimationController 420ms easeOut）
	modulate.a = 0.0
	# Card 挂在 CenterContainer(wrap) 下面，不是 TutorialOverlay 的直接子节点。
	# 旧代码 get_node_or_null("Card") 找不到 → 卡片空着、dim 又吞掉所有点击，玩家只看到一坨黑框且无法操作。
	var card := find_child("Card", true, false) as Control
	if card != null:
		card.position.y += 14
	var t := create_tween()
	t.set_parallel(true)
	t.tween_property(self, "modulate:a", 1.0, UI.motion_duration(FADE_IN))
	if card != null:
		t.tween_property(card, "position:y", card.position.y - 14, UI.motion_duration(FADE_IN)) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _build() -> void:
	# 遮罩：源端 Colors.black.withAlpha(184)。
	# 【UX-1】不再放「点任意处关闭」的全屏 hit 按钮——那是误触跳过教学的根源。
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 184.0 / 255.0)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP  # 挡住底层点击，强制走按钮
	add_child(dim)

	var wrap := CenterContainer.new()
	wrap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(wrap)

	# 全站统一的金框面板（与登录/商店/更新提示同一套九宫格）
	var card := UI.dialog_panel(CARD_MAX_W)
	card.name = "Card"
	wrap.add_child(card)
	_fill_step()


func _fill_step() -> void:
	# 必须递归查：Card 的父节点是 wrap(CenterContainer)
	var card := find_child("Card", true, false) as PanelContainer
	if card == null:
		return
	for c in card.get_children():
		c.queue_free()
	var box := UI.vbox(0)
	box.add_theme_constant_override("separation", 0)
	card.add_child(box)

	match _step:
		0:
			# 第 1 步：欢迎（沿用原有三键文案）
			var glyph := UI.label("戰", 56, Color(UI.GOLD.r, UI.GOLD.g, UI.GOLD.b, 210.0 / 255.0))
			glyph.add_theme_font_override("font", UI.title_font())
			glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			box.add_child(glyph)
			box.add_child(UI.vspace(18))
			var title := UI.label(Locale.t("tutorial.welcome", {}, "欢迎来到战国卡牌"), UI.FS_H2, UI.TEXT)
			title.add_theme_font_override("font", UI.title_font())
			title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			box.add_child(title)
			box.add_child(UI.vspace(14))
			var desc := UI.multiline_label(Locale.t("tutorial.welcome_desc", {}, ""), UI.FS_BODY, UI.TEXT_DIM)
			desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			box.add_child(desc)
			_actions(box, Locale.t("tutorial.next", {}, "Next"), false)
		1:
			# 第 2 步：怎么出牌
			_step_page(box, "⚔",
					Locale.t("tutorial.play_title", {}, "How to play cards"),
					Locale.t("tutorial.play_desc", {},
							"Drag a card from your hand to the field. Cards you cannot afford are dimmed."),
					Locale.t("tutorial.next", {}, "Next"), false)
		2:
			# 第 3 步：回合与倒计时
			_step_page(box, "⏳",
					Locale.t("tutorial.turn_title", {}, "Your turn"),
					Locale.t("tutorial.turn_desc", {},
							"Play cards, then end your turn. New players get 40 seconds per turn for the first 3 matches."),
					Locale.t("tutorial.finish", {}, "Start playing"), true)
	var card2 := card as Control
	if card2 != null:
		card2.custom_minimum_size = Vector2(CARD_MAX_W, 0)


func _step_page(box: VBoxContainer, glyph_text: String, title_text: String,
		desc_text: String, btn_text: String, finish: bool) -> void:
	var glyph := UI.label(glyph_text, 52, UI.GOLD)
	glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(glyph)
	box.add_child(UI.vspace(16))
	var title := UI.label(title_text, UI.FS_H2, UI.TEXT)
	title.add_theme_font_override("font", UI.title_font())
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(title)
	box.add_child(UI.vspace(14))
	var desc := UI.multiline_label(desc_text, UI.FS_BODY, UI.TEXT_DIM)
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(desc)
	_actions(box, btn_text, finish)


## 底部按钮排：主按钮前进；可选「跳过教学」。
func _actions(box: VBoxContainer, next_text: String, finish: bool) -> void:
	box.add_child(UI.vspace(22))
	var step_label := UI.label("%d / 3" % (_step + 1), UI.FS_TINY, UI.TEXT_DIM)
	step_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(step_label)
	box.add_child(UI.vspace(10))
	var next_btn := UI.primary_button(next_text)
	next_btn.custom_minimum_size = Vector2(0, UI.touch_min_h(54))
	next_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	next_btn.pressed.connect(_advance)
	box.add_child(next_btn)
	if not finish:
		# 显式跳过也算「看完入口页」之外的玩家主动选择——不再是误触
		var skip := UI.ghost_button(Locale.t("tutorial.skip", {}, "Skip tutorial"))
		skip.custom_minimum_size = Vector2(0, UI.touch_min_h(40))
		skip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		skip.pressed.connect(func() -> void: _finish(true))
		box.add_child(UI.vspace(6))
		box.add_child(skip)


func _advance() -> void:
	if _step >= 2:
		_finish(false)
		return
	_step += 1
	Analytics.track("tutorial_step", {"step": _step})
	_fill_step()


func _finish(skipped: bool) -> void:
	if not Meta.tutorial_done:
		Meta.tutorial_done = true
		Meta.save_game()
		Analytics.track("tutorial_done", {"skipped": skipped})
	closed.emit()
	queue_free()
